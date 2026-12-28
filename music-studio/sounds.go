package main

import (
	"context"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"time"
)

//go:embed sound-catalog.json
var soundCatalog []byte

const audioChunkBytes = 1 << 20
const soundReadIdle = 30 * time.Second

type soundFile struct {
	URL    string `json:"url,omitempty"`
	Bytes  int64  `json:"bytes,omitempty"`
	Hash   string `json:"sha256"`
	Root   *int   `json:"root,omitempty"`
	Layer  int    `json:"layer,omitempty"`
	Stroke string `json:"stroke,omitempty"`
	Take   int    `json:"take,omitempty"`
	Mic    string `json:"mic,omitempty"`
}

type soundPatch struct {
	Label      string      `json:"label"`
	Source     string      `json:"source"`
	License    string      `json:"license"`
	LicenseURL string      `json:"license_url"`
	Files      []soundFile `json:"files"`
	Program    *int        `json:"program,omitempty"`
}

type soundStatus struct {
	Label      string `json:"label"`
	Source     string `json:"source"`
	License    string `json:"license"`
	LicenseURL string `json:"license_url"`
	Bytes      int64  `json:"bytes"`
	Ready      bool   `json:"ready"`
	Getting    bool   `json:"getting"`
	Error      string `json:"error,omitempty"`
}

type soundStore struct {
	dir       string
	client    *http.Client
	catalog   map[string]soundPatch
	fluidPath string

	context   context.Context
	cancel    context.CancelFunc
	downloads sync.WaitGroup
	mu        sync.Mutex
	verified  map[string]bool
	files     map[string]soundFile
	getting   map[string]bool
	failures  map[string]string
	fonts     map[string]*soundFont
	uploads   map[string]*fileUpload
}

func newSoundStore(parent context.Context, dir string, client *http.Client, catalog map[string]soundPatch) *soundStore {
	files := make(map[string]soundFile)
	for _, patch := range catalog {
		for _, file := range patch.Files {
			files[file.Hash] = file
		}
	}
	ctx, cancel := context.WithCancel(parent)
	return &soundStore{
		dir: dir, client: client, catalog: catalog, files: files, context: ctx, cancel: cancel,
		verified: make(map[string]bool), getting: make(map[string]bool),
		failures: make(map[string]string), fonts: make(map[string]*soundFont),
		uploads: make(map[string]*fileUpload),
	}
}

func openSoundStore(ctx context.Context) (*soundStore, error) {
	var catalog map[string]soundPatch
	if err := json.Unmarshal(soundCatalog, &catalog); err != nil {
		return nil, fmt.Errorf("open sound catalog: %w", err)
	}
	dir := os.Getenv("MINERVA_PLUGIN_DATA_DIR")
	if dir == "" {
		var err error
		dir, err = soundsDataDir()
		if err != nil {
			return nil, err
		}
	}
	for _, patch := range catalog {
		var pitched bool
		for _, file := range patch.Files {
			pitched = pitched || file.Root != nil
		}
		for _, file := range patch.Files {
			if pitched && (file.Root == nil || *file.Root < 0 || *file.Root > 127) {
				return nil, fmt.Errorf("%s has a sample without a valid root pitch", patch.Label)
			}
			address, err := url.Parse(file.URL)
			if err != nil || !soundSourceAllowed(address) {
				return nil, errors.New("the sound catalog contains an unsupported address")
			}
		}
	}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.ResponseHeaderTimeout = soundReadIdle
	store := newSoundStore(ctx, filepath.Join(dir, "sounds"), &http.Client{
		Transport: transport,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 5 || !soundSourceAllowed(req.URL) {
				return errors.New("sound download redirected away from its source")
			}
			return nil
		},
	}, catalog)
	store.fluidPath = findFluid(ctx)
	return store, nil
}

func soundSourceAllowed(address *url.URL) bool {
	if address.Scheme != "https" || address.User != nil || (address.Port() != "" && address.Port() != "443") {
		return false
	}
	switch address.Hostname() {
	case "github.com", "raw.githubusercontent.com", "release-assets.githubusercontent.com":
		return true
	}
	return false
}

// Minerva's marketplace replaces the plugin installation, while preserving
// user://plugins/data/<id>. The backend is launched without a data-directory
// argument, so resolve the same Godot app-data location for each platform.
func soundsDataDir() (string, error) {
	var base, godot string
	var err error
	switch runtime.GOOS {
	case "windows", "darwin":
		base, err = os.UserConfigDir()
		godot = "Godot"
	default:
		base = os.Getenv("XDG_DATA_HOME")
		if base == "" {
			var home string
			home, err = os.UserHomeDir()
			base = filepath.Join(home, ".local", "share")
		}
		godot = "godot"
	}
	if err != nil {
		return "", err
	}
	return filepath.Join(base, godot, "app_userdata", "Minerva", "plugins", "data", "music_studio"), nil
}

func (s *soundStore) cachedPath(file soundFile) string {
	return filepath.Join(s.dir, file.Hash)
}

func checkSoundFile(ctx context.Context, path string, spec soundFile) bool {
	if ctx.Err() != nil {
		return false
	}
	file, err := os.Open(path)
	if err != nil {
		return false
	}
	defer file.Close()
	hash := sha256.New()
	n, err := io.Copy(hash, io.LimitReader(cancelableSoundReader{ctx, file}, spec.Bytes+1))
	return err == nil && n == spec.Bytes && hex.EncodeToString(hash.Sum(nil)) == spec.Hash
}

type cancelableSoundReader struct {
	ctx    context.Context
	source io.Reader
}

func (r cancelableSoundReader) Read(p []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.source.Read(p)
}

func (s *soundStore) ready(ctx context.Context, file soundFile) bool {
	s.mu.Lock()
	checked, known := s.verified[file.Hash]
	s.mu.Unlock()
	if known {
		return checked
	}
	ok := checkSoundFile(ctx, s.cachedPath(file), file)
	s.mu.Lock()
	if old, exists := s.verified[file.Hash]; exists {
		ok = old
	} else {
		s.verified[file.Hash] = ok
	}
	s.mu.Unlock()
	return ok
}

func (s *soundStore) status(ctx context.Context, id string, patch soundPatch) soundStatus {
	result := soundStatus{
		Label: patch.Label, Source: patch.Source, License: patch.License,
		LicenseURL: patch.LicenseURL, Ready: true,
	}
	if patch.Program == nil || s.fluidPath == "" {
		for _, file := range patch.Files {
			if !s.ready(ctx, file) {
				result.Ready = false
				result.Bytes += file.Bytes
			}
		}
	}
	key := s.downloadKey(id, patch)
	s.mu.Lock()
	result.Getting, result.Error = s.getting[key], s.failures[key]
	s.mu.Unlock()
	return result
}

func (s *soundStore) downloadKey(id string, patch soundPatch) string {
	if patch.Program != nil {
		return patch.Files[0].Hash
	}
	return id
}

// get is the only path allowed to start an outside request. Checking the
// catalog, opening a song and reading cached audio never call it.
func (s *soundStore) get(ctx context.Context, id string, patch soundPatch) soundStatus {
	status := s.status(ctx, id, patch)
	if status.Ready {
		return status
	}
	key := s.downloadKey(id, patch)
	s.mu.Lock()
	if !s.getting[key] {
		delete(s.failures, key)
		s.getting[key] = true
		s.downloads.Add(1)
		go s.download(key, patch.Files)
	}
	s.mu.Unlock()
	status.Getting, status.Error = true, ""
	return status
}

func (s *soundStore) download(key string, files []soundFile) {
	defer s.downloads.Done()
	ctx, cancel := context.WithCancel(s.context)
	defer cancel()
	queue := make(chan soundFile, len(files))
	for _, file := range files {
		queue <- file
	}
	close(queue)
	var workers sync.WaitGroup
	var failed error
	var first sync.Once
	for i := 0; i < min(4, len(files)); i++ {
		workers.Add(1)
		go func() {
			defer workers.Done()
			for file := range queue {
				if ctx.Err() != nil {
					return
				}
				if s.ready(ctx, file) {
					continue
				}
				if err := s.fetchFile(ctx, file); err != nil {
					first.Do(func() { failed = err; cancel() })
					return
				}
				s.mu.Lock()
				s.verified[file.Hash] = true
				s.mu.Unlock()
			}
		}()
	}
	workers.Wait()
	s.mu.Lock()
	delete(s.getting, key)
	if failed != nil {
		s.failures[key] = failed.Error()
	}
	s.mu.Unlock()
}

func (s *soundStore) fetchFile(ctx context.Context, spec soundFile) error {
	if err := os.MkdirAll(s.dir, 0700); err != nil {
		return errors.New("could not create the sound folder")
	}
	requestCtx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	req, err := http.NewRequestWithContext(requestCtx, http.MethodGet, spec.URL, nil)
	if err != nil {
		return errors.New("invalid sound address")
	}
	response, err := s.client.Do(req)
	if err != nil {
		return errors.New("the sound source could not be reached")
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return fmt.Errorf("the sound source returned HTTP %d", response.StatusCode)
	}
	file, err := os.CreateTemp(s.dir, ".sound-*")
	if err != nil {
		return errors.New("could not create a temporary sound file")
	}
	defer os.Remove(file.Name())

	hash := sha256.New()
	stalled := errors.New("the sound source stopped sending data")
	idle := time.AfterFunc(soundReadIdle, func() { cancel(stalled) })
	defer idle.Stop()
	watch := soundProgressReader{response.Body, idle}
	n, copyErr := io.Copy(io.MultiWriter(file, hash), io.LimitReader(watch, spec.Bytes+1))
	idle.Stop()
	closeErr := file.Close()
	if errors.Is(context.Cause(requestCtx), stalled) {
		return stalled
	}
	if copyErr != nil || closeErr != nil {
		return errors.New("could not finish writing the sound")
	}
	if n != spec.Bytes || hex.EncodeToString(hash.Sum(nil)) != spec.Hash {
		return errors.New("the downloaded sound failed verification")
	}
	path := s.cachedPath(spec)
	if err := os.Rename(file.Name(), path); err != nil && !checkSoundFile(ctx, path, spec) {
		return errors.New("could not save the verified sound")
	}
	return nil
}

type soundProgressReader struct {
	source io.Reader
	idle   *time.Timer
}

func (r soundProgressReader) Read(buf []byte) (int, error) {
	n, err := r.source.Read(buf)
	if n > 0 {
		r.idle.Reset(soundReadIdle)
	}
	return n, err
}

func readAudioChunk(ctx context.Context, source io.ReaderAt, size, offset int64) (any, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if offset < 0 || offset >= size {
		return nil, errors.New("invalid audio offset")
	}
	data := make([]byte, min(size-offset, audioChunkBytes))
	if _, err := source.ReadAt(data, offset); err != nil {
		return nil, errors.New("could not read the cached sound")
	}
	return map[string]any{"data": data, "size": size}, nil
}

func (s *soundStore) sample(ctx context.Context, hash string, offset int64) (any, error) {
	spec, ok := s.files[hash]
	if !ok || !s.ready(ctx, spec) {
		return nil, errors.New("the sound is not downloaded")
	}
	file, err := os.Open(s.cachedPath(spec))
	if err != nil {
		return nil, errors.New("the cached sound is missing")
	}
	defer file.Close()
	return readAudioChunk(ctx, file, spec.Bytes, offset)
}
