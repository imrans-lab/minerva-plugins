package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

const workTag = "secretary:work"

type desk struct {
	Name       string `json:"name"`
	Path       string `json:"path"`
	Generation string `json:"open_generation"`
	Storage    string `json:"storage_mode"`
	ReadOnly   string `json:"read_only_reason"`
}

type docketItem struct {
	ID          string   `json:"id"`
	Type        string   `json:"type"`
	Title       string   `json:"title"`
	Description string   `json:"description"`
	Status      string   `json:"status"`
	Storage     string   `json:"storage"`
	Updated     string   `json:"updated_at"`
	Tags        []string `json:"tags"`
	Token       string   `json:"item_token"`
}

type work struct {
	Why          string       `json:"why"`
	Who          []string     `json:"who"`
	WaitingFor   string       `json:"waiting_for"`
	WaitingSince string       `json:"waiting_since"`
	NeedsOwner   bool         `json:"needs_owner"`
	Next         string       `json:"next_step"`
	LooksDone    bool         `json:"looks_finished"`
	AsOf         string       `json:"as_of"`
	Author       string       `json:"written_by"`
	Linked       string       `json:"tracker_item"`
	Main         *bool        `json:"on_main"`
	Installed    *bool        `json:"installed"`
	Released     *bool        `json:"released"`
	SessionRefs  []sessionRef `json:"sessions,omitempty"`
}

type row struct {
	work
	ID            string        `json:"id"`
	Title         string        `json:"title"`
	Group         string        `json:"group"`
	RecordedGroup string        `json:"recorded_group"`
	Stamp         string        `json:"stamp"`
	Problem       string        `json:"problem,omitempty"`
	Done          bool          `json:"done"`
	Confirmed     *localTime    `json:"confirmed,omitempty"`
	Waiting       *localTime    `json:"waiting,omitempty"`
	Sessions      []sessionView `json:"session_views,omitempty"`
	Picks         []sessionRef  `json:"picks,omitempty"`
	Unconfirmed   []string      `json:"unconfirmed,omitempty"`
	Requests      []workRequest `json:"requests,omitempty"`
	RequestOnly   bool          `json:"request_only,omitempty"`
	age           time.Time
}

type localTime struct {
	Unix  int64  `json:"unix"`
	Exact string `json:"exact"`
}

func displayTime(stamp time.Time) *localTime {
	if stamp.IsZero() {
		return nil
	}
	return &localTime{Unix: stamp.Unix(), Exact: stamp.Local().Format("2006-01-02 15:04:05 -07:00")}
}

type boardAction struct {
	ID        string     `json:"id"`
	Stamp     string     `json:"stamp"`
	Done      *bool      `json:"done"`
	Session   sessionRef `json:"session"`
	Unlink    bool       `json:"unlink"`
	Path      string     `json:"path"`
	Create    *bool      `json:"create"`
	ReplyID   commentID  `json:"reply_id"`
	ReplyText string     `json:"reply_text"`
	Fresh     bool       `json:"fresh"`
}

func (s *server) docket(ctx context.Context, tool string, args map[string]any, target any) error {
	return s.capability(ctx, "mcp.proxy:minerva_docket_"+tool, args, target)
}

// Resolve the only allowed desk by its configured file. Never let Docket
// choose its primary project implicitly.
func (s *server) resolveDesk(ctx context.Context) (desk, error) {
	var setting struct{ Value string }
	if err := s.capability(ctx, "host.settings.get", map[string]any{"key": "desk_file"}, &setting); err != nil {
		return desk{}, err
	}
	path := setting.Value
	for _, part := range strings.FieldsFunc(path, func(r rune) bool {
		return r == '/' || (os.PathSeparator == '\\' && r == '\\')
	}) {
		if part == ".." {
			return desk{}, fmt.Errorf("Set Desk file to a path without parent directory (..) components")
		}
	}
	if relative, ok := strings.CutPrefix(path, "~/"); ok {
		home, err := os.UserHomeDir()
		if err != nil {
			return desk{}, fmt.Errorf("Resolve the desk file relative to your home directory: %w", err)
		}
		path = filepath.Join(home, filepath.FromSlash(relative))
	}
	if !filepath.IsAbs(path) {
		return desk{}, fmt.Errorf("Set Desk file in Secretary settings to the absolute path of the Docket project")
	}
	path = filepath.Clean(path)
	var listing struct{ Projects []desk }
	if err := s.docket(ctx, "project_list", map[string]any{}, &listing); err != nil {
		return desk{}, fmt.Errorf("Desk unavailable: %w", err)
	}
	var match desk
	for _, project := range listing.Projects {
		if project.Name != "" && project.Generation != "" && project.Storage == "durable" &&
			filepath.IsAbs(project.Path) && filepath.Clean(project.Path) == path &&
			!strings.EqualFold(project.Name, "master") {
			if match.Name != "" {
				return desk{}, fmt.Errorf("The configured desk file has more than one open project")
			}
			match = project
		}
	}
	if match.Name == "" {
		return desk{}, deskSetupFor(path)
	}
	return match, nil
}

func (d desk) check(other desk) error {
	if d != other {
		return fmt.Errorf("The desk changed. Refresh and try again")
	}
	return nil
}

// Query and Get contain the same display fields. Tie an action to those
// fields and the currently open desk, then use Docket's token for the write.
func (item docketItem) stamp(d desk) string {
	identity := fmt.Sprintf("%q %q %q %q %q %q %q",
		d.Path, d.Generation, item.ID, item.Title, item.Status, item.Description, item.Updated)
	return fmt.Sprintf("%x", sha256.Sum256([]byte(identity)))
}

func (item docketItem) row(d desk) row {
	r := row{ID: item.ID, Title: item.Title, Stamp: item.stamp(d), Done: item.Status == "done"}
	bodyError := json.Unmarshal([]byte(item.Description), &r.work)
	at, timeError := time.Parse(time.RFC3339, r.AsOf)
	if timeError == nil {
		r.age = at
		r.Confirmed = displayTime(at)
	}
	switch {
	case bodyError != nil:
		r.Problem = "The description does not contain a complete work record."
	case timeError != nil || strings.TrimSpace(r.Why) == "" || strings.TrimSpace(r.Author) == "" ||
		strings.TrimSpace(r.Next) == "" || r.Who == nil || (r.NeedsOwner && strings.TrimSpace(r.WaitingFor) == ""):
		r.Problem = "Record why, who, next step, as of and author. Include what it waits for if it needs the owner."
	}
	var waitingAge *time.Time
	if r.NeedsOwner && r.WaitingSince != "" {
		waiting, err := time.Parse(time.RFC3339, r.WaitingSince)
		if err != nil {
			r.Problem = "Use an explicit time offset for waiting since."
		} else {
			waitingAge = &waiting
		}
	}
	if item.Type != "work_item" {
		r.Problem = "Use a Docket work item for this record."
	}
	r.Who = slices.DeleteFunc(r.Who, func(person string) bool { return strings.TrimSpace(person) == "" })
	switch {
	case r.Problem != "":
		r.Group = "Incomplete"
	case r.Done:
		r.Group = "Done"
	case r.NeedsOwner:
		r.Group = "Waiting for you"
		r.Waiting = r.Confirmed
		if waitingAge != nil {
			r.age = *waitingAge
			r.Waiting = displayTime(*waitingAge)
		}
	case r.LooksDone:
		r.Group = "Looks finished, still open"
	case len(r.Who) == 0:
		r.Group = "Nobody on it"
	default:
		r.Group = "Being worked on"
	}
	return r
}

func (s *server) boardRows(ctx context.Context) (desk, []row, error) {
	d, err := s.resolveDesk(ctx)
	if err != nil {
		return d, nil, err
	}
	var listing struct{ Items []docketItem }
	if err := s.docket(ctx, "query", map[string]any{
		"project": d.Name, "detail": "full",
		"filter": map[string]any{"conditions": []map[string]any{
			{"field": "tags", "op": "eq", "value": workTag},
			{"field": "tags", "op": "eq", "value": requestTag, "conj": "or"},
			{"field": "status", "op": "neq", "value": "done"},
		}},
	}, &listing); err != nil {
		return d, nil, fmt.Errorf("Could not read desk: %w", err)
	}
	if listing.Items == nil {
		return d, nil, fmt.Errorf("Docket returned no work record list")
	}
	rows := make([]row, 0, len(listing.Items))
	var requests []docketItem
	for _, item := range listing.Items {
		if slices.Contains(item.Tags, requestTag) {
			if item.Status != "done" {
				requests = append(requests, item)
			}
			continue
		}
		r := item.row(d)
		r.RecordedGroup = r.Group
		rows = append(rows, r)
	}
	rows = s.addRequestRows(ctx, d, rows, requests)
	if err := s.sameDesk(ctx, d); err != nil {
		return d, nil, err
	}
	slices.SortFunc(rows, func(a, b row) int {
		if order := a.age.Compare(b.age); order != 0 {
			return order
		}
		return strings.Compare(a.ID, b.ID)
	})
	return d, rows, nil
}

type boardReading struct {
	body       map[string]any
	err        error
	summary    boardContext
	readAt     time.Time
	epoch      *int
	generation uint64
}

func (s *server) readSharedBoard(ctx context.Context, maxAge time.Duration) boardReading {
	s.boardMu.Lock()
	defer s.boardMu.Unlock()
	generation := s.boardGeneration.Load()
	if s.lastBoard.generation == generation && time.Since(s.lastBoard.readAt) < maxAge {
		return s.lastBoard
	}
	sources := make(chan map[string]sourceRead, 1)
	go func() { sources <- s.observe(ctx) }()
	d, rows, err := s.boardRows(ctx)
	evidence := <-sources
	sessions := showSessions(ctx, d, rows, evidence)
	readAt := time.Now()
	reading := boardReading{
		body: map[string]any{"ok": true, "rows": rows, "read_only": d.ReadOnly,
			"session_board": sessions, "checked_at": displayTime(readAt)},
		err: err, summary: formatBoardContext(rows, sessions, evidence, err),
		readAt: readAt, generation: generation, epoch: evidence["Minerva chats"].epoch,
	}
	s.lastBoard = reading
	s.publishReading(ctx, reading)
	return reading
}

func (s *server) board(ctx context.Context, fresh bool) (map[string]any, error) {
	maxAge := 15 * time.Second
	if fresh {
		maxAge = 0
	}
	reading := s.readSharedBoard(ctx, maxAge)
	if reading.generation != s.boardGeneration.Load() {
		reading = s.readSharedBoard(ctx, maxAge)
	}
	return reading.body, reading.err
}

func (s *server) checkedItem(ctx context.Context, action boardAction) (desk, docketItem, error) {
	if action.ID == "" || action.Stamp == "" {
		return desk{}, docketItem{}, fmt.Errorf("Choose a current work row first")
	}
	d, err := s.resolveDesk(ctx)
	if err != nil {
		return desk{}, docketItem{}, err
	}
	if d.ReadOnly != "" {
		return desk{}, docketItem{}, fmt.Errorf("Desk is read-only: %s", d.ReadOnly)
	}
	var item docketItem
	if err := s.docket(ctx, "get", map[string]any{"project": d.Name, "id": action.ID, "include": []string{}}, &item); err != nil {
		return desk{}, docketItem{}, err
	}
	if item.ID != action.ID || item.Type != "work_item" || !slices.Contains(item.Tags, workTag) ||
		item.stamp(d) != action.Stamp || item.Token == "" {
		return desk{}, docketItem{}, fmt.Errorf("The work row changed or does not support guarded updates. Refresh and try again")
	}
	return d, item, nil
}

func (s *server) setDone(ctx context.Context, action boardAction) error {
	if action.Done == nil {
		return fmt.Errorf("Choose a current work row first")
	}
	d, item, err := s.checkedItem(ctx, action)
	if err != nil {
		return err
	}
	if (item.Status == "done") == *action.Done {
		return nil
	}
	current, err := s.resolveDesk(ctx)
	if err != nil {
		return err
	}
	if err := d.check(current); err != nil {
		return err
	}
	to, note := "done", "Marked done from the Secretary board"
	if !*action.Done {
		to, note = "open", "Reopened from the Secretary board"
	}
	var result struct{ ID, Status string }
	err = s.docket(ctx, "transition", map[string]any{
		"project": d.Name, "id": item.ID, "to": to, "note": note, "expected_item_token": item.Token,
	}, &result)
	if err != nil {
		return fmt.Errorf("Could not confirm the change. Refresh before trying again: %w", err)
	}
	if result.ID != item.ID || result.Status != to {
		return fmt.Errorf("Docket did not confirm the change. Refresh before trying again")
	}
	return nil
}
