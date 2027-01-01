package main

import (
	"context"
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
	wakeUnknown  = "Saved, wake unconfirmed"
	wakeSent     = "Wake sent"
	wakePickedUp = "Picked up"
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
	ID       string     `json:"id"`
	Stamp    string     `json:"stamp"`
	DraftKey string     `json:"draft_key"`
	Title    string     `json:"title"`
	Problem  string     `json:"problem,omitempty"`
	Asked    *localTime `json:"asked,omitempty"`
	Reply    *comment   `json:"reply,omitempty"`
	State    string     `json:"state,omitempty"`
	age      time.Time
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
		DraftKey: (docketItem{ID: item.ID}).stamp(d)}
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
	req.age, req.Asked = asked, displayTime(asked)
	return req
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
		if c.ItemID == r.ID && c.Author == replyAuthor && c.ParentID == 0 &&
			(r.Reply == nil || c.ID > r.Reply.ID) {
			r.Reply = c
		}
	}
	if r.Reply == nil {
		return
	}
	r.State = "Saved"
	prefix := strconv.FormatInt(int64(r.Reply.ID), 10) + " "
	ack := "Secretary: picked up " + r.Session.Source + " " + r.Session.ID
	for _, c := range comments {
		if c.ItemID != r.ID {
			continue
		}
		if c.ParentID == r.Reply.ID && c.Author == r.AskedBy && c.Text == ack {
			r.State = wakePickedUp
			return
		}
		if receipt, ok := strings.CutPrefix(c.Text, prefix); ok && c.Author == wakeAuthor && c.ParentID == 0 {
			if receipt == wakeSent || receipt == wakeUnknown || receipt == wakeUnsent {
				r.State = receipt
			}
		}
	}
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
		needsAttention := req.Problem == "" && req.State != wakeSent && req.State != wakePickedUp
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
	return item, nil
}

func (s *server) sameDesk(ctx context.Context, previous desk) error {
	current, err := s.resolveDesk(ctx)
	if err != nil {
		return err
	}
	return previous.check(current)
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
	if err := s.sameDesk(ctx, d); err != nil {
		return nil, err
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
		var saved comment
		if err := s.docket(ctx, "comment", map[string]any{
			"project": d.Name, "action": "add", "item_id": item.ID,
			"author": replyAuthor, "text": action.ReplyText,
		}, &saved); err != nil || saved.ID <= 0 || saved.ItemID != item.ID {
			return nil, fmt.Errorf("%s", notConfirmed)
		}
		replyID = saved.ID
	}
	if err := s.sameDesk(ctx, d); err != nil {
		return nil, fmt.Errorf("%s", notConfirmed)
	}
	checked, err := s.getRequest(ctx, d, item.ID)
	if err != nil || checked.Description != item.Description || checked.Type != item.Type || checked.Storage != item.Storage {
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
	if req.State == wakeSent || req.State == wakePickedUp {
		return map[string]any{"ok": true, "state": req.State}, nil
	}
	state := s.wakeRequest(ctx, d, req, replyID)
	result := map[string]any{"ok": true, "state": state}
	if err := s.sameDesk(ctx, d); err != nil {
		result["warning"] = "Could not record the wake status on the desk."
		return result, nil
	}
	var receipt comment
	if err := s.docket(ctx, "comment", map[string]any{
		"project": d.Name, "action": "add", "item_id": item.ID, "author": wakeAuthor,
		"text": strconv.FormatInt(int64(replyID), 10) + " " + state,
	}, &receipt); err != nil || receipt.ID <= 0 || receipt.ItemID != item.ID {
		result["warning"] = "Could not record the wake status on the desk."
	}
	return result, nil
}
