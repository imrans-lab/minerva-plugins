// Secretary's centre panel uses MCP over stdio. The panel channels are not
// published as agent tools. Outside agents write their work records in Docket.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"sync"
	"time"
)

type message struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
	Result json.RawMessage `json:"result"`
	Error  *struct {
		Message string `json:"message"`
	} `json:"error"`
}

type server struct {
	encoder *json.Encoder
	output  sync.Mutex
	replies sync.Mutex
	pending map[string]chan message
	next    int
}

func (s *server) send(payload map[string]any) {
	s.output.Lock()
	defer s.output.Unlock()
	payload["jsonrpc"] = "2.0"
	if err := s.encoder.Encode(payload); err != nil {
		log.Printf("write host message: %v", err)
	}
}

func (s *server) reply(request message, result any) {
	s.send(map[string]any{"id": request.ID, "result": result})
}

func (s *server) capability(ctx context.Context, name string, args map[string]any, target any) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	s.replies.Lock()
	s.next++
	id := fmt.Sprintf("secretary-cap-%d", s.next)
	receive := make(chan message, 1)
	s.pending[id] = receive
	s.replies.Unlock()
	defer func() {
		s.replies.Lock()
		delete(s.pending, id)
		s.replies.Unlock()
	}()
	s.send(map[string]any{"id": id, "method": "minerva/capability",
		"params": map[string]any{"capability": name, "args": args}})
	select {
	case <-ctx.Done():
		return fmt.Errorf("%s did not answer: %w", name, ctx.Err())
	case msg := <-receive:
		if msg.Error != nil {
			return fmt.Errorf("%s: %s", name, msg.Error.Message)
		}
		var envelope struct {
			Success bool            `json:"success"`
			Result  json.RawMessage `json:"result"`
			Error   string          `json:"error_message"`
		}
		if err := json.Unmarshal(msg.Result, &envelope); err != nil {
			return fmt.Errorf("%s returned an unreadable reply: %w", name, err)
		}
		if !envelope.Success {
			if envelope.Error == "" {
				envelope.Error = "host call failed"
			}
			return fmt.Errorf("%s: %s", name, envelope.Error)
		}
		if err := json.Unmarshal(envelope.Result, target); err != nil {
			return fmt.Errorf("%s returned unreadable data: %w", name, err)
		}
		return nil
	}
}

func (s *server) handle(ctx context.Context, msg message) {
	var call struct {
		Name      string      `json:"name"`
		Arguments boardAction `json:"arguments"`
	}
	ctx, cancel := context.WithTimeout(ctx, 22*time.Second)
	defer cancel()
	var body any
	err := json.Unmarshal(msg.Params, &call)
	if err == nil {
		switch call.Name {
		case "secretary_board":
			body, err = s.board(ctx)
		case "secretary_done":
			err = s.setDone(ctx, call.Arguments)
			body = map[string]bool{"ok": true}
		default:
			err = fmt.Errorf("unknown Secretary panel channel %q", call.Name)
		}
	}
	if err != nil {
		body = map[string]any{"ok": false, "error": err.Error()}
	}
	data, err := json.Marshal(body)
	if err != nil {
		data = []byte(`{"ok":false,"error":"Could not encode the board response"}`)
	}
	s.reply(msg, map[string]any{"content": []map[string]string{{"type": "text", "text": string(data)}}})
}

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	s := &server{encoder: json.NewEncoder(os.Stdout), pending: make(map[string]chan message)}
	lines := bufio.NewScanner(os.Stdin)
	lines.Buffer(make([]byte, 4096), 4<<20)
	for lines.Scan() {
		var msg message
		if err := json.Unmarshal(lines.Bytes(), &msg); err != nil {
			log.Printf("read host message: %v", err)
			continue
		}
		if msg.Method == "" {
			var id string
			if err := json.Unmarshal(msg.ID, &id); err == nil {
				s.replies.Lock()
				if waiter := s.pending[id]; waiter != nil {
					waiter <- msg
					delete(s.pending, id)
				}
				s.replies.Unlock()
			}
			continue
		}
		if len(msg.ID) == 0 {
			continue
		}
		switch msg.Method {
		case "initialize":
			s.reply(msg, map[string]any{"protocolVersion": "2024-11-05", "capabilities": map[string]any{"tools": map[string]any{}},
				"serverInfo": map[string]string{"name": "secretary", "version": "0.1.0"}})
		case "tools/list":
			s.reply(msg, map[string]any{"tools": []any{}})
		case "tools/call":
			go s.handle(ctx, msg)
		case "ping", "shutdown":
			s.reply(msg, map[string]any{})
		default:
			s.send(map[string]any{"id": msg.ID, "error": map[string]any{"code": -32601, "message": "unknown method"}})
		}
	}
	if err := lines.Err(); err != nil {
		log.Printf("read host stream: %v", err)
	}
}
