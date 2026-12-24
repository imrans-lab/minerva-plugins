package main

import (
	"bufio"
	"encoding/json"
	"os"
)

type request struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
}

func main() {
	in := bufio.NewScanner(os.Stdin)
	out := json.NewEncoder(os.Stdout)
	for in.Scan() {
		var message request
		if err := json.Unmarshal(in.Bytes(), &message); err != nil || message.ID == nil {
			continue
		}
		reply := map[string]any{"jsonrpc": "2.0", "id": message.ID}
		switch message.Method {
		case "initialize":
			reply["result"] = map[string]any{
				"protocolVersion": "2025-06-18",
				"serverInfo":      map[string]string{"name": "Graphics Trial", "version": "0.0.1"},
				"capabilities":    map[string]any{"tools": map[string]any{}},
			}
		case "tools/list":
			reply["result"] = map[string]any{"tools": []any{}}
		case "ping":
			reply["result"] = map[string]any{}
		default:
			reply["error"] = map[string]any{"code": -32601, "message": "Method not found"}
		}
		if err := out.Encode(reply); err != nil {
			return
		}
	}
}
