package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
)

const maxRequestBytes = 8 << 20

type request struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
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

func reply(call request) response {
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
	default:
		message.Error = &rpcError{-32601, "Method not found"}
	}
	return message
}

// The host owns this stdio process and closes its pipes to shut it down.
// There is no per-request I/O beyond framing on those pipes.
func serve(input io.Reader, output io.Writer) error {
	scanner := bufio.NewScanner(input)
	// Allow the complete Minerva bulk message plus its line delimiter.
	scanner.Buffer(make([]byte, 64<<10), maxRequestBytes+2)
	encoder := json.NewEncoder(output)
	for scanner.Scan() {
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
		if err := encoder.Encode(reply(call)); err != nil {
			return fmt.Errorf("write reply: %w", err)
		}
	}
	return scanner.Err()
}

func main() {
	if err := serve(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
