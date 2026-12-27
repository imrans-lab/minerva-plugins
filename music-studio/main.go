package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
)

const maxRequestBytes = 8 << 20

type request struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

type response struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id"`
	Result  any             `json:"result,omitempty"`
	Error   *rpcError       `json:"error,omitempty"`
}

func reply(ctx context.Context, sounds *soundStore, call request) response {
	message := response{JSONRPC: "2.0", ID: call.ID}
	switch call.Method {
	case "initialize":
		message.Result = map[string]any{
			"protocolVersion": "2025-06-18",
			"capabilities":    map[string]any{"tools": struct{}{}},
			"serverInfo":      map[string]string{"name": "music_studio", "version": "1"},
		}
	case "tools/list":
		message.Result = struct {
			Tools []struct{} `json:"tools"`
		}{Tools: []struct{}{}}
	case "tools/call":
		var input struct {
			Name      string       `json:"name"`
			Arguments soundRequest `json:"arguments"`
		}
		if err := json.Unmarshal(call.Params, &input); err != nil {
			message.Error = &rpcError{-32602, "Invalid sound request"}
			break
		}
		result, err := sounds.soundCall(ctx, input.Name, input.Arguments)
		if err != nil {
			result = map[string]any{"success": false, "error": err.Error()}
		}
		text, marshalErr := json.Marshal(result)
		if marshalErr != nil {
			message.Error = &rpcError{-32603, "Could not encode sound response"}
			break
		}
		message.Result = map[string]any{"content": []map[string]string{
			{"type": "text", "text": string(text)},
		}, "isError": err != nil}
	default:
		message.Error = &rpcError{-32601, "Method not found"}
	}
	return message
}

// The host owns this stdio process and closes its pipes to shut it down.
func serve(ctx context.Context, input io.Reader, output io.Writer, sounds *soundStore) error {
	scanner := bufio.NewScanner(input)
	// Allow the complete Minerva bulk message plus its line delimiter.
	scanner.Buffer(make([]byte, 64<<10), maxRequestBytes+2)
	encoder := json.NewEncoder(output)
	for scanner.Scan() {
		if err := ctx.Err(); err != nil {
			return err
		}
		if len(scanner.Bytes()) > maxRequestBytes {
			return fmt.Errorf("request exceeds %d bytes", maxRequestBytes)
		}
		var call request
		if err := json.Unmarshal(scanner.Bytes(), &call); err != nil {
			return fmt.Errorf("parse request: %w", err)
		}
		if len(call.ID) == 0 {
			continue
		}
		if err := encoder.Encode(reply(ctx, sounds, call)); err != nil {
			return fmt.Errorf("write reply: %w", err)
		}
	}
	return scanner.Err()
}

func main() {
	ctx := context.Background()
	sounds, err := openSoundStore(ctx)
	if err == nil {
		err = serve(ctx, os.Stdin, os.Stdout, sounds)
		sounds.close()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
