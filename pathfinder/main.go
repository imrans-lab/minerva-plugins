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
	page := schema("url")
	page["properties"] = map[string]any{
		"url": map[string]any{"type": "string"}, "around": map[string]any{"type": "string"},
		"part": map[string]any{"type": "integer", "minimum": 1},
	}
	return []tool{
		{"search", "Search Wikipedia for public information about a job, school, or place.", schema("query")},
		{"read_page", "Read an HTTPS page on a .gov, .edu, or Wikipedia host. Use around for the first part near a word, or part to read another part.", page},
		{"wage", "Look up the national annual BLS wage percentiles for an official NN-NNNN occupation code. If unsure of the code, verify it from a reliable source before calling.", schema("occupation_code")},
	}
}

func reply(ctx context.Context, service *research, call request) response {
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
		result, err := service.call(ctx, call.Params)
		if err != nil {
			message.Result = map[string]any{"content": []map[string]string{{"type": "text", "text": err.Error()}}, "isError": true}
		} else {
			encoded, err := json.Marshal(result)
			if err != nil {
				message.Error = &rpcError{-32603, "Could not encode the research result"}
			} else {
				message.Result = map[string]any{"content": []map[string]string{{"type": "text", "text": string(encoded)}}}
			}
		}
	default:
		message.Error = &rpcError{-32601, "Method not found"}
	}
	return message
}

func forwardHostEvent(raw json.RawMessage, encoder *json.Encoder) error {
	var event struct {
		Event   string `json:"event"`
		Payload struct {
			ChatID  string `json:"chat_id"`
			Outcome string `json:"outcome"`
		} `json:"payload"`
	}
	if err := json.Unmarshal(raw, &event); err != nil {
		return nil
	}
	if event.Event != "chat.turn_completed" || event.Payload.ChatID == "" {
		return nil
	}
	switch event.Payload.Outcome {
	case "ok", "error", "cancelled":
	default:
		return nil
	}
	return encoder.Encode(map[string]any{"jsonrpc": "2.0", "method": "minerva/plugin_event",
		"params": map[string]any{"event": "pathfinder.turn_finished", "payload": event.Payload}})
}

func serve(ctx context.Context, service *research, input io.Reader, output io.Writer) error {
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
			if call.Method == "minerva/host_event" {
				if err := forwardHostEvent(call.Params, encoder); err != nil {
					return fmt.Errorf("forward chat status: %w", err)
				}
			}
			continue
		}
		if err := encoder.Encode(reply(ctx, service, call)); err != nil {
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
	if err := serve(ctx, newResearch(), os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
