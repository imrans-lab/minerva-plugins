package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"hash"
	"io"
	"math"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
	"unicode"
)

// Godot writes whole numbers as JSON floats when it forwards panel requests.
type soundInteger int64

func (value *soundInteger) UnmarshalJSON(data []byte) error {
	n, err := strconv.ParseFloat(string(data), 64)
	if err != nil || math.Trunc(n) != n || n < -maxFontBytes || n > maxFontBytes {
		return errors.New("invalid whole number")
	}
	*value = soundInteger(n)
	return nil
}

type soundRequest struct {
	Name       string       `json:"name"`
	FirstBar   soundInteger `json:"first_bar"`
	LastBar    soundInteger `json:"last_bar"`
	Instrument string       `json:"instrument"`
	Preset     string       `json:"preset"`
	Hash       string       `json:"sha256"`
	Offset     soundInteger `json:"offset"`
	Zone       soundInteger `json:"zone"`
	Upload     string       `json:"upload"`
	Size       soundInteger `json:"size"`
	Data       []byte       `json:"data"`
}

type fileUpload struct {
	name    string
	export  bool
	file    *os.File
	hash    hash.Hash
	size    int64
	written int64
	last    time.Time
}

func (s *soundStore) fontDir() string { return filepath.Join(s.dir, "fonts") }

func (s *soundStore) completeUpload(ctx context.Context, id string) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	upload := s.uploads[id]
	if upload == nil || upload.export || upload.written != upload.size {
		return nil, errors.New("the SoundFont upload is incomplete")
	}
	delete(s.uploads, id)
	defer os.Remove(upload.file.Name())
	if err := upload.file.Close(); err != nil {
		return nil, errors.New("could not finish saving the SoundFont")
	}
	font, err := openSoundFont(ctx, upload.file.Name())
	if err != nil {
		return nil, err
	}
	key := hex.EncodeToString(upload.hash.Sum(nil))
	path := filepath.Join(s.fontDir(), key+".sf2")
	if _, err := os.Stat(path); errors.Is(err, os.ErrNotExist) {
		if err := os.Rename(upload.file.Name(), path); err != nil {
			return nil, errors.New("could not save the SoundFont")
		}
	} else if err != nil {
		return nil, errors.New("could not check the SoundFont folder")
	}
	font.path = path
	s.fonts[key] = font
	return s.listFonts(ctx)
}

func (s *soundStore) cancelUpload(id string) {
	if upload := s.uploads[id]; upload != nil {
		delete(s.uploads, id)
		upload.file.Close()
		os.Remove(upload.file.Name())
	}
}

func (s *soundStore) close() {
	s.cancel()
	s.downloads.Wait()
	for id := range s.uploads {
		s.cancelUpload(id)
	}
}

func (s *soundStore) beginUpload(ctx context.Context, size int64, exportName string) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	directory, prefix, minimum := s.fontDir(), ".font-*", int64(12)
	export := exportName != ""
	if export {
		home, err := os.UserHomeDir()
		if err != nil {
			return nil, fmt.Errorf("locate home folder: %w", err)
		}
		music := filepath.Join(home, "Music")
		if info, err := os.Stat(music); err == nil && info.IsDir() {
			home = music
		}
		directory, prefix, minimum = filepath.Join(home, "Music Studio"), ".export-*", 44
	}
	if size < minimum || size > maxFontBytes {
		return nil, errors.New("invalid upload size")
	}
	for id, upload := range s.uploads {
		if time.Since(upload.last) > 2*time.Minute {
			s.cancelUpload(id)
		}
	}
	if len(s.uploads) >= 2 {
		return nil, errors.New("wait for another audio transfer to finish")
	}
	if err := os.MkdirAll(directory, 0700); err != nil {
		return nil, errors.New("could not create the audio folder")
	}
	key := make([]byte, 16)
	if _, err := rand.Read(key); err != nil {
		return nil, err
	}
	id := hex.EncodeToString(key)
	file, err := os.CreateTemp(directory, prefix)
	if err != nil {
		return nil, errors.New("could not create a temporary audio file")
	}
	s.uploads[id] = &fileUpload{name: exportName, export: export, file: file, size: size, hash: sha256.New(), last: time.Now()}
	return map[string]any{"upload": id}, nil
}

func (s *soundStore) writeUpload(ctx context.Context, q soundRequest, export bool) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	upload := s.uploads[q.Upload]
	if upload == nil || upload.export != export || int64(q.Offset) != upload.written || len(q.Data) > audioChunkBytes ||
		len(q.Data) == 0 || int64(len(q.Data)) > upload.size-upload.written {
		return nil, errors.New("invalid audio upload chunk")
	}
	if _, err := io.MultiWriter(upload.file, upload.hash).Write(q.Data); err != nil {
		s.cancelUpload(q.Upload)
		return nil, errors.New("could not save the audio data")
	}
	upload.written += int64(len(q.Data))
	upload.last = time.Now()
	return map[string]any{"offset": upload.written}, nil
}

func exportName(title string, first, last int64) (string, error) {
	if first < 1 || last < first {
		return "", errors.New("invalid export bar range")
	}
	var name strings.Builder
	for _, ch := range title {
		if name.Len() >= 90 {
			break
		}
		if unicode.IsControl(ch) || strings.ContainsRune(`<>:"/\|?*`, ch) {
			ch = ' '
		}
		name.WriteRune(ch)
	}
	stem := strings.Trim(strings.Join(strings.Fields(name.String()), " "), ". ")
	if stem == "" {
		stem = "Untitled song"
	}
	// Windows reserves device names even with a file extension.
	device, _, _ := strings.Cut(stem, ".")
	device = strings.ToUpper(strings.TrimSpace(device))
	switch device {
	case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$",
		"COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "COM¹", "COM²", "COM³",
		"LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9", "LPT¹", "LPT²", "LPT³":
		stem = "Music - " + stem
	}
	return fmt.Sprintf("%s - bars %d-%d", stem, first, last), nil
}

func (s *soundStore) finishExport(ctx context.Context, id string) (any, error) {
	upload := s.uploads[id]
	if upload == nil || !upload.export || upload.written != upload.size {
		return nil, errors.New("the WAV transfer is incomplete")
	}
	defer s.cancelUpload(id)
	var header [44]byte
	if _, err := upload.file.ReadAt(header[:], 0); err != nil {
		return nil, fmt.Errorf("read WAV header: %w", err)
	}
	le := binary.LittleEndian
	if string(header[:4]) != "RIFF" || string(header[8:16]) != "WAVEfmt " ||
		string(header[36:40]) != "data" || le.Uint16(header[20:22]) != 1 ||
		le.Uint16(header[22:24]) != 2 || le.Uint32(header[24:28]) != 48000 ||
		le.Uint16(header[34:36]) != 16 || int64(le.Uint32(header[4:8])) != upload.size-8 ||
		int64(le.Uint32(header[40:44])) != upload.size-44 || (upload.size-44)%4 != 0 {
		return nil, errors.New("invalid stereo PCM WAV data")
	}
	if err := upload.file.Close(); err != nil {
		return nil, fmt.Errorf("close WAV: %w", err)
	}
	for suffix := 1; ; suffix++ {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		name := upload.name
		if suffix > 1 {
			name = fmt.Sprintf("%s (%d)", name, suffix)
		}
		path := filepath.Join(filepath.Dir(upload.file.Name()), name+".wav")
		// A hard link makes the complete file visible without replacing a prior export.
		err := os.Link(upload.file.Name(), path)
		if err == nil {
			return map[string]any{"path": path, "bytes": upload.size}, nil
		}
		if !errors.Is(err, os.ErrExist) {
			return nil, fmt.Errorf("publish WAV without overwriting: %w", err)
		}
	}
}

func (s *soundStore) listFonts(ctx context.Context) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	type choice struct {
		Key  string `json:"key"`
		Name string `json:"name"`
	}
	result := []choice{}
	entries, err := os.ReadDir(s.fontDir())
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, fmt.Errorf("list saved SoundFonts: %w", err)
	}
	for _, entry := range entries {
		key, suffix := strings.CutSuffix(entry.Name(), ".sf2")
		if !suffix || len(key) != 2*sha256.Size {
			continue
		}
		if _, err := hex.DecodeString(key); err != nil {
			continue
		}
		font := s.fonts[key]
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		if font == nil {
			loaded, err := openSoundFont(ctx, filepath.Join(s.fontDir(), entry.Name()))
			if err != nil {
				continue
			}
			font = loaded
			s.fonts[key] = font
		}
		for _, preset := range font.presets {
			name := preset.Name
			if name == "" {
				name = fmt.Sprintf("Bank %d, program %d", preset.Bank, preset.Program)
			}
			result = append(result, choice{Key: fontKey(key, preset), Name: name})
		}
	}
	return map[string]any{"fonts": result}, nil
}

func (s *soundStore) lookupFont(ctx context.Context, id string, patch soundPatch, preset string) (*soundFont, int, int, error) {
	if err := ctx.Err(); err != nil {
		return nil, 0, 0, err
	}
	if preset != "" {
		key, bank, program, err := parsePresetKey(preset)
		if err != nil {
			return nil, 0, 0, err
		}
		font := s.fonts[key]
		if font == nil {
			return nil, 0, 0, errors.New("the selected SoundFont is missing")
		}
		return font, bank, program, nil
	}
	if patch.Program == nil || !s.status(ctx, id, patch).Ready {
		return nil, 0, 0, errors.New("the SoundFont is not downloaded")
	}
	path := s.fluidPath
	if path == "" {
		path = s.cachedPath(patch.Files[0])
	}
	font := s.fonts[path]
	if font == nil {
		loaded, err := openSoundFont(ctx, path)
		if err != nil {
			return nil, 0, 0, err
		}
		font = loaded
		s.fonts[path] = font
	}
	return font, 0, *patch.Program, nil
}

func (s *soundStore) playData(ctx context.Context, name string, q soundRequest, patch soundPatch) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if q.Preset == "" && patch.Program == nil && name == "music_studio_sound_assets" {
		if !s.status(ctx, q.Instrument, patch).Ready {
			return nil, errors.New("the instrument still needs sounds")
		}
		files := append([]soundFile(nil), patch.Files...)
		for i := range files {
			files[i].URL = ""
		}
		return map[string]any{"files": files}, nil
	}
	font, bank, program, err := s.lookupFont(ctx, q.Instrument, patch, q.Preset)
	if err != nil {
		return nil, err
	}
	zones, err := font.zones(bank, program)
	if err != nil {
		return nil, err
	}
	if name == "music_studio_sound_assets" {
		return map[string]any{"zones": zones}, nil
	}
	if q.Zone < 0 || int(q.Zone) >= len(zones) {
		return nil, errors.New("invalid sample for this SoundFont program")
	}
	data, err := font.pcm(ctx, zones[q.Zone])
	if err != nil {
		return nil, errors.New("could not decode the SoundFont sample")
	}
	return readAudioChunk(ctx, bytes.NewReader(data), int64(len(data)), int64(q.Offset))
}

func (s *soundStore) soundCall(ctx context.Context, name string, q soundRequest) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	switch name {
	case "music_studio_sound_catalog":
		status := make(map[string]soundStatus, len(s.catalog))
		for id, patch := range s.catalog {
			status[id] = s.status(ctx, id, patch)
		}
		return map[string]any{"instruments": status}, nil
	case "music_studio_sound_chunk":
		return s.sample(ctx, q.Hash, int64(q.Offset))
	case "music_studio_sound_fonts":
		return s.listFonts(ctx)
	case "music_studio_sound_import_begin":
		return s.beginUpload(ctx, int64(q.Size), "")
	case "music_studio_sound_import_write":
		return s.writeUpload(ctx, q, false)
	case "music_studio_sound_import_finish":
		return s.completeUpload(ctx, q.Upload)
	case "music_studio_sound_export_begin":
		name, err := exportName(q.Name, int64(q.FirstBar), int64(q.LastBar))
		if err != nil {
			return nil, err
		}
		return s.beginUpload(ctx, int64(q.Size), name)
	case "music_studio_sound_export_write":
		return s.writeUpload(ctx, q, true)
	case "music_studio_sound_export_finish":
		return s.finishExport(ctx, q.Upload)
	case "music_studio_sound_import_cancel", "music_studio_sound_export_cancel":
		s.cancelUpload(q.Upload)
		return map[string]any{}, nil
	}
	patch, exists := s.catalog[q.Instrument]
	if !exists && q.Preset == "" {
		return nil, errors.New("the instrument has no recorded sound")
	}
	switch name {
	case "music_studio_sound_status":
		if exists {
			return s.status(ctx, q.Instrument, patch), nil
		}
	case "music_studio_sound_get":
		if exists {
			return s.get(ctx, q.Instrument, patch), nil
		}
	case "music_studio_sound_assets", "music_studio_sound_font_chunk":
		return s.playData(ctx, name, q, patch)
	}
	return nil, errors.New("unknown sound request")
}
