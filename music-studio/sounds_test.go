package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"sync/atomic"
	"testing"
	"time"
)

func TestGettingSound(t *testing.T) {
	wav := []byte{
		'R', 'I', 'F', 'F', 40, 0, 0, 0, 'W', 'A', 'V', 'E', 'f', 'm', 't', ' ',
		16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 128, 62, 0, 0, 2, 0, 16, 0,
		'd', 'a', 't', 'a', 4, 0, 0, 0, 0, 8, 0, 248,
	}
	damaged := append([]byte(nil), wav...)
	damaged[len(damaged)-1] ^= 1
	var requests atomic.Int32
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data := wav
		if requests.Add(1) == 1 {
			data = damaged
		}
		if _, err := w.Write(data); err != nil {
			t.Error(err)
		}
	}))
	defer server.Close()
	digest := sha256.Sum256(wav)
	file := soundFile{URL: server.URL, Bytes: int64(len(wav)), Hash: hex.EncodeToString(digest[:])}
	patch := soundPatch{Label: "Test drum", License: "Test", Files: []soundFile{file}}
	catalog := map[string]soundPatch{"kick": patch}
	dir := t.TempDir()
	ctx := context.Background()
	store := newSoundStore(ctx, dir, server.Client(), catalog)
	defer store.close()

	if state := store.status(ctx, "kick", patch); state.Ready || state.Bytes != file.Bytes || requests.Load() != 0 {
		t.Fatalf("checking the catalog must display the download size without contacting the source: %+v", state)
	}
	if _, err := store.sample(ctx, file.Hash, 0); err == nil || requests.Load() != 0 {
		t.Fatal("a missing sound must wait for explicit approval")
	}
	get := func() soundStatus {
		t.Helper()
		store.get(ctx, "kick", patch)
		deadline := time.Now().Add(4 * time.Second)
		for time.Now().Before(deadline) {
			state := store.status(ctx, "kick", patch)
			if !state.Getting {
				return state
			}
			time.Sleep(10 * time.Millisecond)
		}
		t.Fatal("the local download did not finish")
		return soundStatus{}
	}
	if state := get(); state.Ready || state.Error == "" || requests.Load() != 1 {
		t.Fatalf("a corrupted file of exactly the right length must fail verification: %+v", state)
	}
	if _, err := os.Stat(store.cachedPath(file)); !os.IsNotExist(err) {
		t.Fatalf("the failed download became visible as a cached sound: %v", err)
	}
	if state := get(); !state.Ready || state.Error != "" || state.Bytes != 0 || requests.Load() != 2 {
		t.Fatalf("retry should make the instrument ready: %+v", state)
	}

	server.Close()
	restarted := newSoundStore(ctx, dir, server.Client(), catalog)
	defer restarted.close()
	if state := restarted.status(ctx, "kick", patch); !state.Ready || state.Bytes != 0 {
		t.Fatalf("restarted plugin could not find the verified sound without the server: %+v", state)
	}
	request := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"music_studio_sound_chunk","arguments":{"sha256":"` + file.Hash + `","offset":0.0}}}` + "\n"
	var output bytes.Buffer
	if err := serve(ctx, bytes.NewBufferString(request), &output, restarted); err != nil {
		t.Fatal(err)
	}
	var message struct {
		Result struct {
			Content []struct{ Text string }
			IsError bool
		}
	}
	if err := json.Unmarshal(output.Bytes(), &message); err != nil || message.Result.IsError || len(message.Result.Content) != 1 {
		t.Fatalf("the restarted plugin could not serve the panel request: %s", output.Bytes())
	}
	var chunk struct{ Data []byte }
	if err := json.Unmarshal([]byte(message.Result.Content[0].Text), &chunk); err != nil ||
		!bytes.Equal(chunk.Data, wav) || requests.Load() != 2 {
		t.Fatalf("the restarted plugin did not supply the exact WAV for offline playback: %v", err)
	}
}
