package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"math"
	"slices"
	"strconv"
	"strings"
	"time"
)

const (
	requestTag   = "secretary:request"
	replyAuthor  = "Owner via Secretary"
	wakeAuthor   = "Secretary delivery"
	wakeUnsent   = "Saved, not woken"
	wakeUnknown  = "Saved, may have been woken"
	wakeSent     = "Wake sent"
	wakePickedUp = "Picked up"
	wakeStarted  = "Wake attempt started"
)

type requestRecord struct {
	WorkID   string     `json:"work_id"`
	Question string     `json:"question"`
	AskedBy  string     `json:"asked_by"`
	AskedAt  string     `json:"asked_at"`
	Session  sessionRef `json:"session"`
	Socket   string     `json:"claude_socket,omitempty"`
}

type workRequest struct {
	requestRecord
	ID           string     `json:"id"`
	Stamp        string     `json:"stamp"`
	DraftKey     string     `json:"draft_key"`
	Title        string     `json:"title"`
	Problem      string     `json:"problem,omitempty"`
	Asked        *localTime `json:"asked,omitempty"`
	Reply        *comment   `json:"reply,omitempty"`
	Earlier      *comment   `json:"earlier_reply,omitempty"`
	State        string     `json:"state,omitempty"`
	WakeAccepted bool       `json:"-"`
	Wakeable     bool       `json:"wakeable,omitempty"`
	RetryFailed  bool       `json:"retry_failed,omitempty"`
	Binding      string     `json:"binding,omitempty"`
	age          time.Time
}

// The host can serialize a JSON integer as an integral floating-point value.
type commentID int64

func (id *commentID) UnmarshalJSON(data []byte) error {
	var value float64
	if err := json.Unmarshal(data, &value); err != nil {
		return err
	}
	if value < 0 || value > (1<<53)-1 || math.Trunc(value) != value {
		return fmt.Errorf("invalid Docket comment ID")
	}
	*id = commentID(value)
	return nil
}

type comment struct {
	ID       commentID `json:"id"`
	ItemID   string    `json:"item_id"`
	ParentID commentID `json:"parent_id"`
	Author   string    `json:"author"`
	Text     string    `json:"text"`
}

func (item docketItem) request(d desk) workRequest {
	req := workRequest{ID: item.ID, Title: item.Title, Stamp: item.stamp(d),
		DraftKey: (docketItem{ID: item.ID}).stamp(desk{Path: d.Path})}
	if item.Type != "work_item" || (item.Storage != "" && item.Storage != "durable") {
		req.Problem = "Use a durable work item for the request."
		return req
	}
	if err := json.Unmarshal([]byte(item.Description), &req.requestRecord); err != nil {
		req.Problem = "The request description is not valid JSON."
		return req
	}
	asked, err := time.Parse(time.RFC3339, req.AskedAt)
	_, workIDError := hex.DecodeString(req.WorkID)
	if err != nil || len(req.WorkID) != 32 || workIDError != nil ||
		strings.TrimSpace(req.Question) == "" || strings.TrimSpace(req.AskedBy) == "" ||
		req.Session.ID == "" || !slices.Contains([]string{"Claude Code", "Codex", "Minerva terminals"}, req.Session.Source) {
		req.Problem = "The request needs a full work ID, question, asker, time and exact session."
		return req
	}
	identity := fmt.Sprintf("%q %q %q %q %q %q %q", req.ID, req.WorkID, req.Question,
		req.AskedBy, req.AskedAt, req.Session.Source, req.Session.ID)
	req.Binding = fmt.Sprintf("%x", sha256.Sum256([]byte(identity)))
	req.age, req.Asked = asked, displayTime(asked)
	req.Wakeable = req.Session.Source == "Codex" || (claudeWakes && req.Session.Source == "Claude Code" && req.Socket != "")
	return req
}

func (r workRequest) replyAuthor() string {
	return replyAuthor + " " + r.Binding
}

func (s *server) requestComments(ctx context.Context, d desk, id string) ([]comment, error) {
	var list struct {
		ItemID   string    `json:"item_id"`
		Comments []comment `json:"comments"`
	}
	if err := s.docket(ctx, "comment", map[string]any{
		"project": d.Name, "action": "list", "item_id": id,
	}, &list); err != nil {
		return nil, err
	}
	if list.ItemID != id || list.Comments == nil {
		return nil, fmt.Errorf("Docket did not confirm the request's comments")
	}
	return list.Comments, nil
}

func (r *workRequest) readReply(comments []comment) {
	for i := range comments {
		c := &comments[i]
		if c.ItemID != r.ID || c.ParentID != 0 {
			continue
		}
		if c.Author == r.replyAuthor() {
			if r.Reply == nil || c.ID > r.Reply.ID {
				r.Reply = c
			}
		} else if strings.HasPrefix(c.Author, replyAuthor+" ") && (r.Earlier == nil || c.ID > r.Earlier.ID) {
			r.Earlier = c
		}
	}
	if r.Reply == nil {
		return
	}
	r.State = "Saved"
	prefix := strconv.FormatInt(int64(r.Reply.ID), 10) + " "
	ack := "Secretary: picked up " + r.Session.Source + " " + r.Session.ID
	attempts := make(map[commentID]string)
	for _, c := range comments {
		if c.ItemID != r.ID {
			continue
		}
		if c.ParentID == r.Reply.ID && c.Author == r.AskedBy && c.Text == ack {
			r.State = wakePickedUp
			return
		}
		receipt, ok := strings.CutPrefix(c.Text, prefix)
		if !ok || c.Author != wakeAuthor || c.ParentID != 0 {
			continue
		}
		if receipt == wakeStarted {
			attempts[c.ID] = wakeUnknown
			continue
		}
		attemptText, state, ok := strings.Cut(receipt, " ")
		attemptID, err := strconv.ParseInt(attemptText, 10, 64)
		if ok && err == nil && attempts[commentID(attemptID)] != "" &&
			(state == wakeSent || state == wakeUnknown || state == wakeUnsent) {
			attempts[commentID(attemptID)] = state
		}
	}
	var latest commentID
	for id, state := range attempts {
		latest = max(latest, id)
		if state == wakeSent {
			r.WakeAccepted = true
			if r.State != wakeUnknown {
				r.State = wakeSent
			}
		}
		if state == wakeUnknown || r.State == "Saved" {
			r.State = state
		}
	}
	if r.Session.Source == "Codex" && r.WakeAccepted {
		r.State = wakeSent
	}
	r.RetryFailed = attempts[latest] == wakeUnsent && r.State != wakeUnsent
}

func (s *server) addRequestRows(ctx context.Context, d desk, rows []row, items []docketItem) []row {
	workRows := make(map[string]int, len(rows))
	for i, r := range rows {
		workRows[r.ID] = i
	}
	for _, item := range items {
		req := item.request(d)
		if req.Problem == "" {
			comments, err := s.requestComments(ctx, d, req.ID)
			if err != nil {
				req.Problem = "Could not read the request's replies."
			} else {
				req.readReply(comments)
			}
		}
		i, linked := workRows[req.WorkID]
		// Codex confirms that it queued a wake. Claude Code confirms nothing and
		// may be holding it for the owner, so that request waits for pickup.
		handled := req.State == wakePickedUp || (req.WakeAccepted && req.Session.Source == "Codex")
		needsAttention := req.Problem == "" && !handled
		if !linked {
			i = len(rows)
			group := "Waiting for you"
			if !needsAttention {
				group = "Incomplete"
			}
			rows = append(rows, row{ID: req.ID, Title: req.Title, Group: group, RecordedGroup: group,
				Problem: "The linked work is unavailable.", RequestOnly: true, age: req.age})
		}
		r := &rows[i]
		r.Requests = append(r.Requests, req)
		if linked && req.Problem == "" {
			ref := req.Session
			ref.Who = req.AskedBy
			r.SessionRefs = append(r.SessionRefs, ref)
		}
		if needsAttention {
			if r.Group != "Waiting for you" || r.Waiting == nil || req.age.Before(r.age) {
				r.age, r.Waiting = req.age, req.Asked
			}
			r.Group, r.RecordedGroup = "Waiting for you", "Waiting for you"
		}
	}
	for i := range rows {
		slices.SortFunc(rows[i].Requests, func(a, b workRequest) int {
			if order := a.age.Compare(b.age); order != 0 {
				return order
			}
			return strings.Compare(a.ID, b.ID)
		})
	}
	return rows
}

func (s *server) getRequest(ctx context.Context, d desk, id string) (docketItem, error) {
	var item docketItem
	if err := s.docket(ctx, "get", map[string]any{
		"project": d.Name, "id": id, "include": []string{},
	}, &item); err != nil {
		return docketItem{}, err
	}
	if id == "" || item.ID != id || !slices.Contains(item.Tags, requestTag) {
		return docketItem{}, fmt.Errorf("The request changed. Refresh and try again")
	}
	if item.Status == "done" {
		return docketItem{}, fmt.Errorf("This question was closed")
	}
	return item, nil
}

func (s *server) sameDesk(ctx context.Context, previous desk) error {
	current, err := s.resolveDesk(ctx)
	if err != nil {
		return err
	}
	return previous.check(current)
}

func (s *server) addRequestComment(ctx context.Context, d desk, id, author, text string) (commentID, error) {
	var saved comment
	if err := s.docket(ctx, "comment", map[string]any{
		"project": d.Name, "action": "add", "item_id": id, "author": author, "text": text,
	}, &saved); err != nil {
		return 0, err
	}
	if saved.ID <= 0 || saved.ItemID != id || saved.Author != author || saved.Text != text {
		return 0, fmt.Errorf("Docket did not confirm the comment")
	}
	return saved.ID, nil
}

func (s *server) replyToRequest(ctx context.Context, action boardAction) (map[string]any, error) {
	d, err := s.resolveDesk(ctx)
	if err != nil {
		return nil, err
	}
	if d.ReadOnly != "" {
		return nil, fmt.Errorf("Desk is read-only: %s", d.ReadOnly)
	}
	item, err := s.getRequest(ctx, d, action.ID)
	if err != nil {
		return nil, err
	}
	req := item.request(d)
	if req.Problem != "" || req.Stamp != action.Stamp {
		return nil, fmt.Errorf("The request changed or is incomplete. Refresh and try again")
	}
	const notConfirmed = "Reply not confirmed. Your draft is still here. No wake was sent"
	if strings.TrimSpace(action.ReplyText) == "" {
		return nil, fmt.Errorf("Enter a reply")
	}
	replyID := action.ReplyID
	if replyID == 0 {
		// The pinned Docket comment API interprets these literal sequences.
		// Refuse before it can write a different reply.
		for _, literal := range []string{`\n`, `\t`} {
			if strings.Contains(action.ReplyText, literal) {
				return nil, fmt.Errorf("Docket would change the literal sequence %s. Replace it first. You can use / in file paths. Your draft is still here", literal)
			}
		}
		if err := s.sameDesk(ctx, d); err != nil {
			return nil, err
		}
		replyID, err = s.addRequestComment(ctx, d, item.ID, req.replyAuthor(), action.ReplyText)
		if err != nil {
			return nil, fmt.Errorf("%s", notConfirmed)
		}
	}
	if err := s.sameDesk(ctx, d); err != nil {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	checked, err := s.getRequest(ctx, d, item.ID)
	if err != nil {
		return nil, fmt.Errorf("%s. %w", notConfirmed, err)
	}
	if checked.Description != item.Description || checked.Type != item.Type || checked.Storage != item.Storage {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	comments, err := s.requestComments(ctx, d, item.ID)
	if err != nil {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	req.readReply(comments)
	if req.Reply == nil || req.Reply.ID != replyID || req.Reply.Text != action.ReplyText {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	if err := s.sameDesk(ctx, d); err != nil {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	if !req.Wakeable || req.State == wakePickedUp {
		return map[string]any{"ok": true, "state": req.State}, nil
	}
	prefix := strconv.FormatInt(int64(replyID), 10) + " "
	// Keep a durable unknown result until a terminal outcome for this exact
	// attempt is recorded. A lost write or response cannot become "not woken".
	attempt, err := s.addRequestComment(ctx, d, item.ID, wakeAuthor, prefix+wakeStarted)
	if err != nil {
		return map[string]any{"ok": true, "state": "Saved", "warning": "No wake was sent this time because the attempt could not be recorded"}, nil
	}
	if err := s.sameDesk(ctx, d); err != nil {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	current, err := s.getRequest(ctx, d, item.ID)
	if err != nil {
		return nil, fmt.Errorf("%s. %w", notConfirmed, err)
	}
	route := current.request(d)
	if route.Binding != req.Binding {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	state := s.wakeRequest(ctx, d, route, replyID)
	result := map[string]any{"ok": true, "state": wakeUnknown}
	if err := s.sameDesk(ctx, d); err == nil {
		receipt := prefix + strconv.FormatInt(int64(attempt), 10) + " " + state
		if _, err := s.addRequestComment(ctx, d, item.ID, wakeAuthor, receipt); err == nil {
			if req.Session.Source == "Codex" && req.WakeAccepted && state == wakeUnsent {
				result["state"], result["warning"] = wakeSent, "The last retry did not reach the session"
			} else if req.State != wakeUnknown || (req.Session.Source == "Codex" && state == wakeSent) {
				result["state"] = state
			}
			return result, nil
		}
	}
	result["warning"] = "Could not record the wake result on the desk"
	return result, nil
}
