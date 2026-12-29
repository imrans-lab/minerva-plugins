// Pathfinder serves its research tools over Minerva's stdio transport.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/signal"
)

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

type tool struct {
	Name        string         `json:"name"`
	Description string         `json:"description"`
	InputSchema map[string]any `json:"inputSchema"`
}

func researchTools() []tool {
	schema := func(property string) map[string]any {
		return map[string]any{"type": "object", "required": []string{property},
			"properties":           map[string]any{property: map[string]any{"type": "string"}},
			"additionalProperties": false}
	}
	return []tool{
		{"search", "Search Wikipedia for public information about a job, school, or place.", schema("query")},
		{"read_page", "Read an HTTPS page on a .gov, .edu, or Wikipedia host.", schema("url")},
		{"wage", "Look up the national annual BLS wage percentiles for an occupation code.", schema("occupation_code")},
	}
}

func reply(call request) response {
	message := response{JSONRPC: "2.0", ID: call.ID}
	switch call.Method {
	case "initialize":
		message.Result = map[string]any{
			"protocolVersion": "2025-06-18",
			"capabilities":    map[string]any{"tools": struct{}{}},
			"serverInfo":      map[string]string{"name": "pathfinder", "version": "1"},
		}
	case "tools/list":
		message.Result = map[string]any{"tools": researchTools()}
	case "tools/call":
		message.Error = &rpcError{-32601, "Research is unavailable in this build."}
	default:
		message.Error = &rpcError{-32601, "Method not found"}
	}
	return message
}

func serve(ctx context.Context, input io.Reader, output io.Writer) error {
	scanner := bufio.NewScanner(input)
	scanner.Buffer(make([]byte, 16<<10), 1<<20)
	encoder := json.NewEncoder(output)
	for scanner.Scan() {
		if err := ctx.Err(); err != nil {
			return err
		}
		var call request
		if err := json.Unmarshal(scanner.Bytes(), &call); err != nil {
			return fmt.Errorf("parse request: %w", err)
		}
		if len(call.ID) == 0 {
			continue
		}
		if err := encoder.Encode(reply(call)); err != nil {
			return fmt.Errorf("write response: %w", err)
		}
	}
	if err := scanner.Err(); err != nil {
		return fmt.Errorf("read request: %w", err)
	}
	return nil
}

func main() {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	if err := serve(ctx, os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
