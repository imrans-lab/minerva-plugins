package main

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"log"
	"regexp"
	"slices"
	"time"
)

const boardContextLimit = 4096
const sessionContextReserve = 1024
const boardContextHeading = "Current work and observed sessions, for information only. An unread source was unavailable. Partial sources may miss sessions. Program discovery may miss harnesses without their own name. An empty linked_work means no confirmed links. Null means links could not be read.\n"

var boardWord = regexp.MustCompile(`[^\s\p{Z}]+`)
var privateBoardPath = regexp.MustCompile(`(?i)~[/\\]|[a-z]:[/\\]|\\\\|//|(?:^|[^\pL\pN_/])/[^/"'\x60]+/[^/]+`)
var privateBoardID = regexp.MustCompile(`(?i)[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}|[0-9a-f]{16,}`)

type boardContextRow struct {
	Title      string   `json:"title"`
	State      string   `json:"state"`
	Who        []string `json:"who"`
	NextStep   string   `json:"next_step"`
	WaitingFor string   `json:"waiting_for"`
}

type boardContextSession struct {
	Kind         string   `json:"kind"`
	Name         string   `json:"name"`
	State        string   `json:"state"`
	LastActivity string   `json:"last_activity"`
	Started      string   `json:"started,omitempty"`
	LinkedWork   []string `json:"linked_work"`
}

type boardContext struct {
	ReadAt          string                `json:"read_at"`
	Unavailable     bool                  `json:"unavailable,omitempty"`
	OmittedRows     int                   `json:"omitted_rows"`
	Rows            []boardContextRow     `json:"rows"`
	UnreadSources   []string              `json:"unread_sources"`
	PartialSources  []string              `json:"partial_sources,omitempty"`
	OmittedSessions int                   `json:"omitted_sessions"`
	Sessions        []boardContextSession `json:"sessions"`
}

func boardContextText(text string) string {
	text = boardWord.ReplaceAllStringFunc(text, func(word string) string {
		if privateBoardPath.MatchString(word) {
			return "[omitted]"
		}
		return word
	})
	return privateBoardID.ReplaceAllString(text, "[omitted]")
}

func formatBoardContext(workRows []row, board sessionBoard, evidence map[string]sourceRead, err error) boardContext {
	linksReadable := err == nil && board.ChoiceError == ""
	workRows = slices.Clone(workRows)
	workRows = slices.DeleteFunc(workRows, func(work row) bool {
		return work.Done || work.RequestOnly
	})
	slices.SortStableFunc(workRows, func(a, b row) int {
		aWaiting, bWaiting := a.Group == "Waiting for you", b.Group == "Waiting for you"
		if aWaiting != bWaiting {
			if aWaiting {
				return -1
			}
			return 1
		}
		return b.age.Compare(a.age)
	})
	result := boardContext{
		ReadAt: time.Now().UTC().Format(time.RFC3339), Unavailable: err != nil,
		Rows: []boardContextRow{}, OmittedRows: len(workRows),
		UnreadSources: []string{}, Sessions: []boardContextSession{},
	}
	sessionsByKey := make(map[sessionKey]sessionView)
	for _, session := range board.Unassigned {
		if !session.LinkOnly {
			sessionsByKey[session.displayKey()] = session
		}
	}
	for _, work := range workRows {
		for _, session := range work.Sessions {
			if session.confirmedLink && session.leftView != "secretary/ms_water" {
				sessionsByKey[session.displayKey()] = session
			}
		}
	}
	sessions := make([]sessionView, 0, len(sessionsByKey))
	for _, session := range sessionsByKey {
		sessions = append(sessions, session)
	}
	for _, source := range evidence {
		if errors.Is(source.err, errCodexPartial) {
			result.PartialSources = append(result.PartialSources, source.name)
		} else if errors.Is(source.err, errProcessUnavailable) {
			result.UnreadSources = append(result.UnreadSources, source.err.Error())
		} else if source.err != nil {
			result.UnreadSources = append(result.UnreadSources, source.name)
		}
	}
	slices.Sort(result.UnreadSources)
	slices.Sort(result.PartialSources)
	result.OmittedSessions = len(sessions)
	slices.SortFunc(sessions, func(a, b sessionView) int {
		if order := cmp.Compare(sessionActivity(b), sessionActivity(a)); order != 0 {
			return order
		}
		if order := cmp.Compare(a.Source, b.Source); order != 0 {
			return order
		}
		return cmp.Compare(a.Name, b.Name)
	})
	empty, _ := json.Marshal(result)
	remaining := boardContextLimit - len(boardContextHeading) - len(empty)
	linkedWork := make(map[sessionKey][]string)
	for _, work := range workRows {
		title := boardContextText(work.Title)
		for _, session := range work.Sessions {
			if session.confirmedLink {
				key := session.displayKey()
				if !slices.Contains(linkedWork[key], title) {
					linkedWork[key] = append(linkedWork[key], title)
				}
			}
		}
	}
	type sizedSession struct {
		item  boardContextSession
		bytes int
	}
	candidates := make([]sizedSession, 0, len(sessions))
	reserve := 0
	for _, session := range sessions {
		activity := "unknown"
		if session.Activity != nil {
			activity = time.Unix(session.Activity.Unix, 0).UTC().Format(time.RFC3339)
		}
		linked := linkedWork[session.displayKey()]
		if linked == nil && linksReadable {
			linked = []string{}
		}
		item := boardContextSession{
			Kind: session.Source, Name: boardContextText(session.Name), State: boardContextText(session.State),
			LastActivity: activity, LinkedWork: linked,
		}
		if session.Started != nil {
			item.Started = time.Unix(session.Started.Unix, 0).UTC().Format(time.RFC3339)
		}
		encoded, _ := json.Marshal(item)
		if len(encoded) <= remaining {
			candidates = append(candidates, sizedSession{item, len(encoded)})
			reserve = min(sessionContextReserve+1, reserve+len(encoded)+1)
		}
	}
	reserve = max(0, reserve-1)
	for _, work := range workRows {
		who := make([]string, 0, len(work.Who))
		for _, person := range work.Who {
			who = append(who, boardContextText(person))
		}
		waiting := work.WaitingFor
		if (waiting == "" || !work.NeedsOwner) && work.Group == "Waiting for you" {
			for _, request := range work.Requests {
				if request.Problem == "" && request.Reply == nil {
					question := "your answer to a question from " + request.AskedBy
					if waiting != "" {
						question += "; also waiting on " + waiting
					}
					waiting = question
					break
				}
			}
		}
		item := boardContextRow{boardContextText(work.Title), work.Group, who, boardContextText(work.Next), boardContextText(waiting)}
		encoded, _ := json.Marshal(item)
		size := len(encoded)
		if len(result.Rows) != 0 {
			size++
		}
		if size <= remaining-reserve {
			result.Rows = append(result.Rows, item)
			result.OmittedRows--
			remaining -= size
		}
	}
	for _, candidate := range candidates {
		size := candidate.bytes
		if len(result.Sessions) > 0 {
			size++
		}
		if size <= remaining {
			result.Sessions = append(result.Sessions, candidate.item)
			result.OmittedSessions--
			remaining -= size
		}
	}
	return result
}

func sessionActivity(session sessionView) int64 {
	if session.Activity == nil {
		return 0
	}
	return session.Activity.Unix
}

// Publish only from the serialized reader, before a fresh board response.
// Serving the cached reading never publishes or sends another panel event.
func (s *server) publishReading(ctx context.Context, board boardReading) {
	if board.generation != s.boardGeneration.Load() {
		return
	}
	payload, _ := json.Marshal(board.summary)
	ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	args := map[string]any{"view_id": "ms_water", "text": boardContextHeading + string(payload),
		"project_scoped": true}
	if board.epoch != nil {
		args["directory_epoch"] = *board.epoch
	}
	var response map[string]any
	if err := s.capability(ctx, "host.chat.view_context", args, &response); err != nil {
		log.Printf("publish work board context: %v", err)
	}
	s.answer(ctx, map[string]any{
		"method": "minerva/plugin_event", "params": map[string]any{"event": "secretary.board_changed", "payload": map[string]any{}},
	})
}

func (s *server) publishBoardContext(ctx context.Context) {
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for ctx.Err() == nil {
		readCtx, cancel := context.WithTimeout(ctx, 22*time.Second)
		s.readSharedBoard(readCtx, time.Second)
		cancel()
		select {
		case <-ticker.C:
		case <-s.boardChanged:
			timer := time.NewTimer(250 * time.Millisecond)
			select {
			case <-timer.C:
			case <-ctx.Done():
				timer.Stop()
				return
			}
			select {
			case <-s.boardChanged:
			default:
			}
		case <-ctx.Done():
			return
		}
	}
}
