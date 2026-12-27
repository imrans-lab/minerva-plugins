package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"unicode/utf8"
)

const maxFontBytes = 512 << 20

type sfChunk struct{ start, size int64 }

type fontPreset struct {
	Bank    int    `json:"bank"`
	Program int    `json:"program"`
	Name    string `json:"name"`
	bag     int
}

type fontZone struct {
	fontPreset
	ID           int     `json:"id"`
	Root         int     `json:"root"`
	Low          int     `json:"low"`
	High         int     `json:"high"`
	VelocityLow  int     `json:"velocity_low"`
	VelocityHigh int     `json:"velocity_high"`
	Tune         int     `json:"tune"`
	LoopStart    float64 `json:"loop_start,omitempty"`
	LoopEnd      float64 `json:"loop_end,omitempty"`
	Rate         int64   `json:"-"`
	samples      []int64
	frames       int64
}

type soundFont struct {
	path    string
	data    sfChunk
	presets []fontPreset
	tables  map[string][]byte
}

func readChunk(ctx context.Context, r io.ReaderAt, start int64, end int64, visit func(string, sfChunk) error) error {
	var header [8]byte
	for at := start; at < end; {
		if err := ctx.Err(); err != nil {
			return err
		}
		if end-at < int64(len(header)) {
			return errors.New("incomplete SoundFont chunk")
		}
		if _, err := r.ReadAt(header[:], at); err != nil {
			return err
		}
		chunk := sfChunk{start: at + 8, size: int64(binary.LittleEndian.Uint32(header[4:]))}
		next := chunk.start + chunk.size + chunk.size%2
		if next > end {
			return errors.New("SoundFont chunk exceeds its container")
		}
		if err := visit(string(header[:4]), chunk); err != nil {
			return err
		}
		at = next
	}
	return nil
}

func openSoundFont(ctx context.Context, path string) (*soundFont, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() || info.Size() > maxFontBytes {
		return nil, errors.New("the SoundFont must be a regular SF2 file under 512 MiB")
	}
	var riff [12]byte
	if _, err := f.ReadAt(riff[:], 0); err != nil {
		return nil, err
	}
	end := int64(binary.LittleEndian.Uint32(riff[4:8])) + 8
	if string(riff[:4]) != "RIFF" || string(riff[8:]) != "sfbk" || end < 12 || end > info.Size() {
		return nil, errors.New("the file is not an SF2 SoundFont")
	}

	tableSizes := map[string]int{"phdr": 38, "pbag": 4, "pgen": 4, "inst": 22, "ibag": 4, "igen": 4, "shdr": 46}
	bank := &soundFont{path: path, tables: make(map[string][]byte)}
	err = readChunk(ctx, f, 12, end, func(id string, list sfChunk) error {
		if id != "LIST" || list.size < 4 {
			return nil
		}
		var kind [4]byte
		if _, err := f.ReadAt(kind[:], list.start); err != nil {
			return err
		}
		return readChunk(ctx, f, list.start+4, list.start+list.size, func(id string, chunk sfChunk) error {
			switch string(kind[:]) {
			case "sdta":
				if id == "smpl" {
					bank.data = chunk
				}
			case "pdta":
				width, needed := tableSizes[id]
				if !needed {
					break
				}
				if chunk.size == 0 || chunk.size > 8<<20 || chunk.size%int64(width) != 0 {
					return errors.New("invalid SoundFont table size")
				}
				data := make([]byte, chunk.size)
				if _, err := f.ReadAt(data, chunk.start); err != nil {
					return err
				}
				bank.tables[id] = data
			}
			return nil
		})
	})
	if err != nil {
		return nil, err
	}
	if len(bank.tables) != len(tableSizes) || bank.data.size < 2 {
		return nil, errors.New("the SoundFont has no PCM samples or is missing preset tables")
	}
	headers := bank.tables["phdr"]
	count := len(headers)/38 - 1
	if count < 1 || count > 2048 {
		return nil, errors.New("invalid SoundFont preset count")
	}
	for i := 0; i < count; i++ {
		row := headers[i*38 : (i+1)*38]
		name := strings.TrimSpace(string(bytes.TrimRight(row[:20], "\x00 ")))
		if !utf8.ValidString(name) {
			name = strings.ToValidUTF8(name, "")
		}
		bank.presets = append(bank.presets, fontPreset{
			Bank: u16(row[22:]), Program: u16(row[20:]),
			Name: name, bag: u16(row[24:]),
		})
	}
	return bank, nil
}

func findFluid(ctx context.Context) string {
	var paths []string
	for _, folder := range []string{"/usr/share/sounds/sf2", "/usr/local/share/sounds/sf2", "/usr/share/soundfonts"} {
		paths = append(paths, filepath.Join(folder, "FluidR3_GM.sf2"))
	}
	if user, err := os.UserHomeDir(); err == nil {
		for _, folder := range []string{".local/share/sounds/sf2", ".local/share/soundfonts", "Library/Audio/Sounds/Banks", "Documents/SoundFonts"} {
			paths = append(paths, filepath.Join(user, folder, "FluidR3_GM.sf2"))
		}
	}
	for _, path := range paths {
		font, err := openSoundFont(ctx, path)
		if err != nil {
			continue
		}
		_, dulcimerErr := font.zones(0, 15)
		_, choirErr := font.zones(0, 52)
		if dulcimerErr == nil && choirErr == nil {
			return path
		}
	}
	return ""
}

func u16(b []byte) int   { return int(binary.LittleEndian.Uint16(b)) }
func i16(value int) int  { return int(int16(value)) }
func u32(b []byte) int64 { return int64(binary.LittleEndian.Uint32(b)) }

type sfGenerators map[int]int

func sfGroups(bags, generators []byte, start, end, reference int) ([]sfGenerators, error) {
	if end < start || end >= len(bags)/4 {
		return nil, errors.New("invalid SoundFont zone index")
	}
	var global sfGenerators
	var groups []sfGenerators
	for bag := start; bag < end; bag++ {
		from, to := u16(bags[bag*4:]), u16(bags[(bag+1)*4:])
		if to < from || to > len(generators)/4 {
			return nil, errors.New("invalid SoundFont generator index")
		}
		values := make(sfGenerators)
		for index, value := range global {
			values[index] = value
		}
		for i := from; i < to; i++ {
			values[u16(generators[i*4:])] = u16(generators[i*4+2:])
		}
		if _, referencePresent := values[reference]; referencePresent {
			groups = append(groups, values)
		} else if bag == start {
			global = values
		}
	}
	return groups, nil
}

func sfRange(g sfGenerators, id int) (int, int) {
	if raw, ok := g[id]; ok {
		return raw & 255, raw >> 8
	}
	return 0, 127
}

func (f *soundFont) zones(bank, program int) ([]fontZone, error) {
	ph, inst := f.tables["phdr"], f.tables["inst"]
	var zones []fontZone
	for i, preset := range f.presets {
		if preset.Bank != bank || preset.Program != program {
			continue
		}
		presetZones, err := sfGroups(f.tables["pbag"], f.tables["pgen"], preset.bag, u16(ph[(i+1)*38+24:]), 41)
		if err != nil {
			return nil, err
		}
		for _, p := range presetZones {
			index := p[41]
			if index >= len(inst)/22-1 {
				return nil, errors.New("invalid SoundFont instrument")
			}
			instrumentZones, err := sfGroups(f.tables["ibag"], f.tables["igen"], u16(inst[index*22+20:]), u16(inst[(index+1)*22+20:]), 53)
			if err != nil {
				return nil, err
			}
			for _, g := range instrumentZones {
				if zone, ok := f.wave(preset, len(zones), p, g); ok {
					zones = append(zones, zone)
				}
				if len(zones) > 512 {
					return nil, errors.New("too many sample zones in the SoundFont preset")
				}
			}
		}
		break
	}
	if len(zones) == 0 {
		return nil, errors.New("the SoundFont preset has no playable PCM sample")
	}
	return zones, nil
}

func (f *soundFont) wave(preset fontPreset, id int, p, g sfGenerators) (fontZone, bool) {
	headers := f.tables["shdr"]
	index := g[53]
	if index >= len(headers)/46-1 {
		return fontZone{}, false
	}
	h := headers[index*46 : (index+1)*46]
	offset := func(a, b int) int64 { return int64(i16(g[a]) + 32768*i16(g[b])) }
	rate := u32(h[36:])
	first := u32(h[20:]) + offset(0, 4)
	end := u32(h[24:]) + offset(1, 12)
	if rate < 4000 || rate > 192000 || first < 0 || end > f.data.size/2 || end <= first {
		return fontZone{}, false
	}
	frames := min(end-first, 10*rate)
	if frames < 2 {
		return fontZone{}, false
	}
	root, hasRoot := g[58]
	if !hasRoot {
		root = int(h[40])
	}
	if root > 127 {
		root = 60
	}
	pLow, pHigh := sfRange(p, 43)
	gLow, gHigh := sfRange(g, 43)
	vLow, vHigh := sfRange(p, 44)
	gvLow, gvHigh := sfRange(g, 44)
	zone := fontZone{
		fontPreset: preset, ID: id, Root: root, Low: max(pLow, gLow), High: min(pHigh, gHigh),
		VelocityLow: max(vLow, gvLow), VelocityHigh: min(vHigh, gvHigh),
		Tune: 100*(i16(g[51])+i16(p[51])) + i16(g[52]) + i16(p[52]) + int(int8(h[41])),
		Rate: rate, samples: []int64{first}, frames: frames,
	}
	if zone.Low > zone.High || zone.VelocityLow > zone.VelocityHigh {
		return fontZone{}, false
	}
	sampleType, partner := u16(h[44:]), u16(h[42:])
	if (sampleType == 2 || sampleType == 4) && partner < len(headers)/46-1 {
		l := headers[partner*46 : (partner+1)*46]
		linkedStart := u32(l[20:]) + offset(0, 4)
		if linkedStart >= 0 && u32(l[36:]) == rate && linkedStart+frames <= min(f.data.size/2, u32(l[24:])+offset(1, 12)) {
			if sampleType == 2 {
				zone.samples = []int64{linkedStart, first}
			} else {
				zone.samples = []int64{first, linkedStart}
			}
		}
	}
	a := u32(h[28:]) + offset(2, 45) - first
	b := u32(h[32:]) + offset(3, 50) - first
	if g[54]&1 != 0 && a >= 0 && a < b && b < frames {
		zone.LoopStart = float64(a) / float64(rate)
		zone.LoopEnd = float64(b) / float64(rate)
	}
	return zone, true
}

func (f *soundFont) pcm(ctx context.Context, zone fontZone) ([]byte, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	file, err := os.Open(f.path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	width := len(zone.samples) * 2
	size := int(zone.frames) * width
	out := make([]byte, 44+size)
	copy(out, "RIFF")
	binary.LittleEndian.PutUint32(out[4:], uint32(len(out)-8))
	copy(out[8:], "WAVEfmt ")
	binary.LittleEndian.PutUint32(out[16:], 16)
	binary.LittleEndian.PutUint16(out[20:], 1)
	binary.LittleEndian.PutUint16(out[22:], uint16(len(zone.samples)))
	binary.LittleEndian.PutUint32(out[24:], uint32(zone.Rate))
	binary.LittleEndian.PutUint32(out[28:], uint32(zone.Rate)*uint32(width))
	binary.LittleEndian.PutUint16(out[32:], uint16(width))
	binary.LittleEndian.PutUint16(out[34:], 16)
	copy(out[36:], "data")
	binary.LittleEndian.PutUint32(out[40:], uint32(size))
	for channel, first := range zone.samples {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		samples := make([]byte, zone.frames*2)
		if _, err := file.ReadAt(samples, f.data.start+first*2); err != nil {
			return nil, err
		}
		for frame := 0; frame < len(samples)/2; frame++ {
			copy(out[44+frame*width+channel*2:], samples[frame*2:frame*2+2])
		}
	}
	return out, nil
}

func parsePresetKey(key string) (string, int, int, error) {
	fields := strings.Split(key, ":")
	if len(fields) != 4 || fields[0] != "sf2" || len(fields[1]) != 64 {
		return "", 0, 0, errors.New("invalid SoundFont choice")
	}
	bank, errBank := strconv.Atoi(fields[2])
	program, errProgram := strconv.Atoi(fields[3])
	if errBank != nil || errProgram != nil {
		return "", 0, 0, errors.New("invalid SoundFont program")
	}
	return fields[1], bank, program, nil
}

func fontKey(hash string, p fontPreset) string {
	return fmt.Sprintf("sf2:%s:%d:%d", hash, p.Bank, p.Program)
}
