// Secretary's centre panel uses MCP over stdio. The panel channels are not
// published as agent tools. Outside agents write their work records in Docket.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"os"
	"sync"
	"sync/atomic"
	"time"
)

const pluginVersion = "0.4.0"

type message struct {
	ID     json.RawMessage `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
	Result json.RawMessage `json:"result"`
	Error  *struct {
		Message string `json:"message"`
	} `json:"error"`
}

type outbound struct {
	ctx     context.Context
	payload map[string]any
	sent    chan error
}

type server struct {
	output          chan outbound
	replies         sync.Mutex
	pending         map[string]chan message
	next            int
	boardChanged    chan struct{}
	boardGeneration atomic.Uint64
	boardMu         sync.Mutex
	lastBoard       boardReading
}

func (s *server) writeOutput(ctx context.Context, encoder *json.Encoder) {
	for {
		select {
		case <-ctx.Done():
			return
		case request := <-s.output:
			err := request.ctx.Err()
			if err == nil {
				err = encoder.Encode(request.payload)
			}
			request.sent <- err
			if err != nil && request.ctx.Err() == nil {
				log.Printf("write host message: %v", err)
				return
			}
		}
	}
}

// Keep a stuck stdout pipe off the request goroutine. Callers own their
// deadlines, and the process can exit when the host closes stdin.
func (s *server) send(ctx context.Context, payload map[string]any) error {
	payload["jsonrpc"] = "2.0"
	sent := make(chan error, 1)
	select {
	case <-ctx.Done():
		return ctx.Err()
	case s.output <- outbound{ctx, payload, sent}:
	}
	select {
	case <-ctx.Done():
		return ctx.Err()
	case err := <-sent:
		return err
	}
}

func (s *server) answer(ctx context.Context, payload map[string]any) {
	ctx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	if err := s.send(ctx, payload); err != nil {
		log.Printf("queue host reply: %v", err)
	}
}

func (s *server) reply(ctx context.Context, request message, result any) {
	s.answer(ctx, map[string]any{"id": request.ID, "result": result})
}

func (s *server) capability(ctx context.Context, name string, args map[string]any, target any) error {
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
	if err := s.send(ctx, map[string]any{"id": id, "method": "minerva/capability",
		"params": map[string]any{"capability": name, "args": args}}); err != nil {
		return fmt.Errorf("queue %s: %w", name, err)
	}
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
	workCtx, cancel := context.WithTimeout(ctx, 22*time.Second)
	defer cancel()
	var body map[string]any
	err := json.Unmarshal(msg.Params, &call)
	if err == nil {
		switch call.Name {
		case "secretary_board":
			body, err = s.board(workCtx, call.Arguments.Fresh)
		case "secretary_done":
			err = s.setDone(workCtx, call.Arguments)
			body = map[string]any{"ok": true}
		case "secretary_link_session":
			err = s.changeLink(workCtx, call.Arguments)
			body = map[string]any{"ok": true}
		case "secretary_setup_desk":
			err = s.setupDesk(workCtx, call.Arguments)
			body = map[string]any{"ok": true}
		case "secretary_reply":
			body, err = s.replyToRequest(workCtx, call.Arguments)
		default:
			err = fmt.Errorf("unknown Secretary panel channel %q", call.Name)
		}
	}
	if err != nil {
		body = map[string]any{"ok": false, "error": err.Error()}
		var setup *deskSetupNeeded
		if call.Name == "secretary_board" && errors.As(err, &setup) {
			body["desk_path"] = setup.Path
			body["create_desk"] = setup.Create
		}
	}
	data, err := json.Marshal(body)
	if err != nil {
		data = []byte(`{"ok":false,"error":"Could not encode the board response"}`)
	}
	s.reply(ctx, msg, map[string]any{"content": []map[string]string{{"type": "text", "text": string(data)}}})
}

func main() {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	s := &server{output: make(chan outbound, 8), pending: make(map[string]chan message), boardChanged: make(chan struct{}, 1)}
	go s.writeOutput(ctx, json.NewEncoder(os.Stdout))
	var startBoardContext sync.Once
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
			switch msg.Method {
			case "notifications/initialized":
				startBoardContext.Do(func() { go s.publishBoardContext(ctx) })
			case "minerva/host_event":
				var notice struct {
					Event string `json:"event"`
				}
				if json.Unmarshal(msg.Params, &notice) == nil && notice.Event == "chat.directory_changed" {
					s.boardGeneration.Add(1)
					select {
					case s.boardChanged <- struct{}{}:
					default:
					}
				}
			}
			continue
		}
		switch msg.Method {
		case "initialize":
			s.reply(ctx, msg, map[string]any{"protocolVersion": "2024-11-05", "capabilities": map[string]any{"tools": map[string]any{}},
				"serverInfo": map[string]string{"name": "secretary", "version": pluginVersion}})
		case "tools/list":
			s.reply(ctx, msg, map[string]any{"tools": []any{}})
		case "tools/call":
			go s.handle(ctx, msg)
		case "ping", "shutdown":
			s.reply(ctx, msg, map[string]any{})
		default:
			s.answer(ctx, map[string]any{"id": msg.ID, "error": map[string]any{"code": -32601, "message": "unknown method"}})
		}
	}
	if err := lines.Err(); err != nil {
		log.Printf("read host stream: %v", err)
	}
}
