package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

type sessionRef struct {
	Source   string `json:"source"`
	ID       string `json:"id"`
	Name     string `json:"name,omitempty"`
	Folder   string `json:"folder,omitempty"`
	Who      string `json:"who,omitempty"`
	Instance string `json:"instance,omitempty"`
}

const (
	waitsForPermission = "waits for permission"
	waitsForAnswer     = "waits for an answer"
)

type sessionView struct {
	sessionRef
	State         string     `json:"state"`
	Activity      *localTime `json:"activity,omitempty"`
	Started       *localTime `json:"started,omitempty"`
	Changed       bool       `json:"changed,omitempty"`
	LinkOnly      bool       `json:"link_only,omitempty"`
	pid           int
	group         int
	harness       string
	primary       sessionKey
	leftView      string
	confirmedLink bool
}

type sourceRead struct {
	name  string
	rows  []sessionView
	err   error
	epoch *int
}

func (s *server) observe(ctx context.Context) map[string]sourceRead {
	ctx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()
	sources := map[string]func(context.Context) ([]sessionView, error){
		"Claude Code": claudeSessions, "Codex": s.codexSessions,
		"Minerva terminals": s.terminalSessions, "Harness programs": processSessions,
	}
	results := make(chan sourceRead, len(sources)+1)
	go func() { results <- s.chatSessions(ctx) }()
	for name, read := range sources {
		go func(name string, read func(context.Context) ([]sessionView, error)) {
			rows, err := read(ctx)
			results <- sourceRead{name: name, rows: rows, err: err}
		}(name, read)
	}
	found := make(map[string]sourceRead, len(sources)+1)
	for range len(sources) + 1 {
		result := <-results
		found[result.name] = result
	}
	joinProcesses(found)
	return found
}

type claudeSession struct {
	ID         string `json:"sessionId"`
	PID        int    `json:"pid"`
	Name       string `json:"name"`
	CWD        string `json:"cwd"`
	UpdatedAt  int64  `json:"updatedAt"`
	Status     string `json:"status"`
	State      string `json:"state"`
	WaitingFor string `json:"waitingFor"`
}

func (session claudeSession) displayState() string {
	switch session.Status {
	case "busy":
		return "working"
	case "idle":
		return "idle"
	case "waiting":
		switch session.WaitingFor {
		case "permission prompt", "sandbox request":
			return waitsForPermission
		case "input needed":
			return waitsForAnswer
		default:
			return "waiting"
		}
	}
	switch session.State {
	case "working", "done", "failed", "stopped":
		return session.State
	case "blocked":
		return "waiting"
	default:
		return "running"
	}
}

func readClaudeSessions(ctx context.Context) ([]claudeSession, error) {
	path, err := claudeExecutable(ctx)
	if err != nil {
		return nil, err
	}
	cmd := exec.CommandContext(ctx, path, "agents", "--json")
	detachListingHelper(cmd)
	cmd.Env = append(cmd.Environ(), "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1")
	cmd.WaitDelay = 500 * time.Millisecond
	data, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("list Claude Code sessions: %w", err)
	}
	var listed []claudeSession
	if err := json.Unmarshal(data, &listed); err != nil || listed == nil {
		return nil, fmt.Errorf("Claude Code did not return an active-session list")
	}
	return listed, nil
}

func claudeSessions(ctx context.Context) ([]sessionView, error) {
	listed, err := readClaudeSessions(ctx)
	if err != nil {
		return nil, err
	}
	rows := make([]sessionView, 0, len(listed))
	for _, item := range listed {
		session := newSession("Claude Code", item.ID, item.Name, item.CWD,
			item.displayState(), millis(item.UpdatedAt))
		session.pid = item.PID
		rows = append(rows, session)
	}
	return rows, nil
}

var errClaudeNotFound = errors.New("Claude Code not found")

func claudeExecutable(ctx context.Context) (string, error) {
	if err := ctx.Err(); err != nil {
		return "", err
	}
	// On Windows, LookPath adds each PATHEXT extension, which finds both the
	// native claude.exe and the claude.cmd that npm installs.
	const name = "claude"
	if path, err := exec.LookPath(name); err == nil {
		return path, nil
	}
	var dirs []string
	if home, err := os.UserHomeDir(); err == nil {
		dirs = append(dirs, filepath.Join(home, ".local", "bin"))
		if runtime.GOOS == "linux" || runtime.GOOS == "darwin" {
			dirs = append(dirs, filepath.Join(home, ".npm-global", "bin"))
		}
	}
	switch runtime.GOOS {
	case "darwin":
		dirs = append(dirs, "/opt/homebrew/bin", "/usr/local/bin")
	case "linux":
		dirs = append(dirs, "/usr/local/bin", "/usr/bin", "/home/linuxbrew/.linuxbrew/bin")
	case "windows":
		if roaming := os.Getenv("APPDATA"); filepath.IsAbs(roaming) {
			dirs = append(dirs, filepath.Join(roaming, "npm"))
		}
		for _, parent := range []string{os.Getenv("LOCALAPPDATA"), os.Getenv("ProgramFiles")} {
			if filepath.IsAbs(parent) {
				dirs = append(dirs, filepath.Join(parent, "Microsoft", "WinGet", "Links"), filepath.Join(parent, "WinGet", "Links"))
			}
		}
	}
	for _, dir := range dirs {
		if err := ctx.Err(); err != nil {
			return "", err
		}
		if path, err := exec.LookPath(filepath.Join(dir, name)); err == nil {
			return path, nil
		}
	}
	return "", errClaudeNotFound
}

func (s *server) terminalSessions(ctx context.Context) ([]sessionView, error) {
	var listing struct {
		Terminals []struct {
			ID, Name string
			Alive    *bool
			CWD      string
			Harness  string
			PID      int   `json:"foreground_pid"`
			Created  int64 `json:"created_at_ms"`
			Input    int64 `json:"last_input_ms"`
		}
	}
	if err := s.capability(ctx, "mcp.proxy:minerva_terminal_list", map[string]any{}, &listing); err != nil {
		return nil, err
	}
	if listing.Terminals == nil {
		return nil, fmt.Errorf("Minerva did not return a terminal list")
	}
	rows := make([]sessionView, 0, len(listing.Terminals))
	for _, item := range listing.Terminals {
		if item.Alive != nil && *item.Alive {
			state := "Open terminal"
			if item.Harness != "" {
				state = "Harness in terminal"
			}
			session := newSession("Minerva terminals", item.ID, item.Name, item.CWD, state, millis(item.Input))
			session.group = item.PID
			if item.Harness == "codex" {
				session.harness = "Codex"
			}
			if item.Created > 0 {
				session.Instance = strconv.FormatInt(item.Created, 10)
			}
			rows = append(rows, session)
		}
	}
	return rows, nil
}

func (s *server) chatSessions(ctx context.Context) sourceRead {
	source := sourceRead{name: "Minerva chats"}
	var listing struct {
		Epoch *int `json:"directory_epoch"`
		Chats []struct {
			ID        string `json:"chat_id"`
			Name      string
			Archived  bool
			AgentMode bool   `json:"agent_mode"`
			LeftView  string `json:"left_view"`
		}
	}
	if err := s.capability(ctx, "mcp.proxy:minerva_list_chats", map[string]any{}, &listing); err != nil {
		source.err = err
		return source
	}
	if listing.Chats == nil {
		source.err = fmt.Errorf("Minerva did not return a chat list")
		return source
	}
	source.epoch = listing.Epoch
	for _, item := range listing.Chats {
		if !item.Archived {
			session := newSession("Minerva chats", item.ID, item.Name, "", "Open chat", nil)
			session.leftView = item.LeftView
			session.LinkOnly = !item.AgentMode || item.LeftView == "secretary/ms_water"
			if item.AgentMode {
				session.State = "Agent mode"
			}
			source.rows = append(source.rows, session)
		}
	}
	return source
}

func millis(stamp int64) *localTime {
	if stamp <= 0 {
		return nil
	}
	return displayTime(time.UnixMilli(stamp))
}

func newSession(source, id, name, folder, state string, activity *localTime) sessionView {
	return sessionView{sessionRef: sessionRef{Source: source, ID: id, Name: name, Folder: folder},
		State: state, Activity: activity}
}

func (s *server) openCodex(ctx context.Context, experimental bool) (*websocket.Conn, error) {
	var setting struct{ Value string }
	if err := s.capability(ctx, "host.settings.get", map[string]any{"key": "codex_server"}, &setting); err != nil {
		return nil, err
	}
	addr, dialer, err := codexEndpoint(setting.Value)
	if err != nil {
		return nil, err
	}
	conn, response, err := dialer.DialContext(ctx, addr, nil)
	if err != nil {
		if response != nil {
			if closeErr := response.Body.Close(); closeErr != nil {
				return nil, fmt.Errorf("close rejected Codex handshake: %w", closeErr)
			}
		}
		return nil, fmt.Errorf("connect to Codex: %w", err)
	}
	ready := false
	defer func() {
		if !ready {
			conn.Close()
		}
	}()
	conn.SetReadLimit(1 << 20)
	deadline := time.Now().Add(4 * time.Second)
	if end, ok := ctx.Deadline(); ok {
		deadline = end
	}
	if err := conn.SetReadDeadline(deadline); err != nil {
		return nil, err
	}
	if err := conn.SetWriteDeadline(deadline); err != nil {
		return nil, err
	}
	if err := codexCall(ctx, conn, 1, "initialize", map[string]any{
		// This app-server identity skips writes to the process originator,
		// User-Agent suffix and automatic gateway-login initialization.
		"capabilities": map[string]bool{"experimentalApi": experimental},
		"clientInfo":   map[string]string{"name": "codex_app_server_daemon", "title": "Secretary", "version": pluginVersion},
	}, nil); err != nil {
		return nil, err
	}
	if err := conn.WriteJSON(map[string]string{"method": "initialized"}); err != nil {
		return nil, err
	}
	ready = true
	return conn, nil
}

func (s *server) codexSessions(ctx context.Context) ([]sessionView, error) {
	conn, err := s.openCodex(ctx, false)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	var rows []sessionView
	var cursor *string
	id := 2
	for {
		params := map[string]any{"limit": 100}
		if cursor != nil {
			params["cursor"] = *cursor
		}
		var page struct {
			Data       []string
			NextCursor *string `json:"nextCursor"`
		}
		if err := codexCall(ctx, conn, id, "thread/loaded/list", params, &page); err != nil {
			return nil, err
		}
		id++
		if page.Data == nil {
			return nil, fmt.Errorf("Codex did not return a loaded-thread list")
		}
		for _, id := range page.Data {
			rows = append(rows, newSession("Codex", id, "", "", "loaded", nil))
		}
		if page.NextCursor == nil {
			break
		}
		cursor = page.NextCursor
	}
	result := rows[:0]
	var readError error
	for _, row := range rows {
		var metadata struct {
			Thread *struct {
				Name      string
				CWD       string
				UpdatedAt int64 `json:"updatedAt"`
				Status    codexThreadStatus
			}
		}
		// Decode only the display metadata. The server also sends a short
		// preview, which is neither mapped, logged nor returned to the panel.
		err := codexCall(ctx, conn, id, "thread/read", map[string]any{
			"threadId": row.ID, "includeTurns": false,
		}, &metadata)
		id++
		if err != nil || metadata.Thread == nil {
			readError = errCodexPartial
			if ctx.Err() != nil {
				break
			}
			continue
		}
		thread := metadata.Thread
		if thread.Status.Type == "notLoaded" {
			continue
		}
		row.Name, row.Folder = thread.Name, thread.CWD
		row.State = thread.Status.displayState()
		if thread.UpdatedAt > 0 {
			row.Activity = displayTime(time.Unix(thread.UpdatedAt, 0))
		}
		result = append(result, row)
	}
	return result, readError
}

var errCodexPartial = errors.New("Codex could be read only in part")

type codexThreadStatus struct {
	Type        string   `json:"type"`
	ActiveFlags []string `json:"activeFlags"`
}

func (status codexThreadStatus) displayState() string {
	switch status.Type {
	case "active":
		var waits []string
		if slices.Contains(status.ActiveFlags, "waitingOnApproval") {
			waits = append(waits, waitsForPermission)
		}
		if slices.Contains(status.ActiveFlags, "waitingOnUserInput") {
			waits = append(waits, waitsForAnswer)
		}
		if len(waits) > 0 {
			return strings.Join(waits, " and ")
		}
		return "working"
	case "idle":
		return "idle"
	case "systemError":
		return "error"
	default:
		return "loaded"
	}
}

type codexAddressError string

func (e codexAddressError) Error() string { return string(e) }

func codexEndpoint(raw string) (string, websocket.Dialer, error) {
	dialer := websocket.Dialer{HandshakeTimeout: 2 * time.Second}
	addr, err := url.Parse(strings.TrimSpace(raw))
	if err == nil && addr.User == nil && addr.RawQuery == "" && !addr.ForceQuery && addr.Fragment == "" {
		switch addr.Scheme {
		case "unix":
			if addr.Host == "" && filepath.IsAbs(addr.Path) {
				var local net.Dialer
				dialer.NetDialContext = func(ctx context.Context, _, _ string) (net.Conn, error) {
					return local.DialContext(ctx, "unix", addr.Path)
				}
				return "ws://localhost", dialer, nil
			}
		case "ws":
			ip := net.ParseIP(addr.Hostname())
			port, portErr := strconv.ParseUint(addr.Port(), 10, 16)
			if ip.IsLoopback() && portErr == nil && port != 0 && (addr.Path == "" || addr.Path == "/") {
				return addr.String(), dialer, nil
			}
		}
	}
	if strings.TrimSpace(raw) == "" {
		return "", dialer, errors.New("Codex server is not set")
	}
	advice := "Codex server address not usable, try ws://127.0.0.1:42881"
	if runtime.GOOS != "windows" {
		advice += " or unix:///absolute/socket/path"
	}
	return "", dialer, codexAddressError(advice)
}

var errCodexRefused = errors.New("Codex request refused")

func codexCall(ctx context.Context, conn *websocket.Conn, id int, method string, params map[string]any, target any) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := conn.WriteJSON(map[string]any{"id": id, "method": method, "params": params}); err != nil {
		return fmt.Errorf("send Codex %s: %w", method, err)
	}
	for {
		var reply struct {
			ID     int
			Result json.RawMessage
			Error  *struct {
				Code    *int
				Message *string
			}
		}
		_, data, err := conn.ReadMessage()
		if err != nil {
			return fmt.Errorf("read Codex %s: %w", method, err)
		}
		if err := json.Unmarshal(data, &reply); err != nil || reply.ID != id {
			continue
		}
		if reply.Error != nil && reply.Error.Code != nil && reply.Error.Message != nil &&
			(len(reply.Result) == 0 || string(reply.Result) == "null") {
			return errCodexRefused
		}
		if reply.Error != nil || len(reply.Result) == 0 {
			return fmt.Errorf("missing or invalid Codex result for %s", method)
		}
		if target == nil {
			return nil
		}
		return json.Unmarshal(reply.Result, target)
	}
}

var errProcessUnavailable = errors.New("Harness program discovery is not available here")

func joinProcesses(sources map[string]sourceRead) {
	programs := sources["Harness programs"].rows
	terminals := sources["Minerva terminals"].rows
	claude := sources["Claude Code"].rows
	byGroup := make(map[int]sessionView)
	for _, program := range programs {
		byGroup[program.group] = program
	}
	claudeKeys := make(map[int]sessionKey)
	for _, session := range claude {
		if session.pid > 0 && session.ID != "" {
			claudeKeys[session.pid] = session.key()
		}
	}
	terminalKeys := make(map[int]sessionKey)
	for i, terminal := range terminals {
		if terminal.group <= 0 || terminal.ID == "" {
			continue
		}
		program := byGroup[terminal.group]
		key := claudeKeys[terminal.group]
		if key.id == "" && program.harness == "Claude Code" {
			key = claudeKeys[program.pid]
		}
		terminals[i].primary = key
		if program.harness != "" {
			terminals[i].harness = program.harness
			terminals[i].State = program.harness + " in terminal"
			terminals[i].Started = program.Started
		}
		if key.id == "" {
			key = terminal.key()
		}
		terminalKeys[terminal.group] = key
	}
	for i, program := range programs {
		key := terminalKeys[program.group]
		if key.id == "" && program.harness == "Claude Code" {
			key = claudeKeys[program.pid]
		}
		programs[i].primary = key
	}
	// A terminal can identify a Codex program, but the app-server does
	// not expose a PID to match that program to a specific Codex session.
	if len(sources["Codex"].rows) > 0 {
		for _, list := range [][]sessionView{programs, terminals} {
			for i, session := range list {
				if session.primary.id == "" && session.harness == "Codex" {
					list[i].State += " (maybe the same as a listed Codex session)"
				}
			}
		}
	}
}
