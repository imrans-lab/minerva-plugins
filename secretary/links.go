package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

type sessionKey struct{ source, id, instance string }

func (ref sessionRef) key() sessionKey { return sessionKey{ref.Source, ref.ID, ref.Instance} }

func (ref sessionRef) verifiable() bool {
	return ref.ID != "" && ref.Source != "" && (ref.Source != "Minerva terminals" || ref.Instance != "")
}

func (ref sessionRef) provesRunning() bool {
	return ref.Source == "Claude Code" || ref.Source == "Codex"
}

func (view sessionView) displayKey() sessionKey {
	if view.primary.id != "" {
		return view.primary
	}
	return view.key()
}

type sessionBoard struct {
	Unassigned  []sessionView `json:"unassigned"`
	Unavailable []string      `json:"unavailable"`
	ChoiceError string        `json:"choice_error,omitempty"`
}

func showSessions(ctx context.Context, d desk, rows []row, evidence map[string]sourceRead) sessionBoard {
	result := sessionBoard{Unassigned: []sessionView{}, Unavailable: []string{}}
	observed := make(map[sessionKey]sessionView)
	ambiguous := make(map[sessionKey]bool)
	for _, source := range evidence {
		if errors.Is(source.err, errCodexPartial) {
			result.Unavailable = append(result.Unavailable, errCodexPartial.Error())
		} else if source.err != nil {
			status := source.name + " unavailable"
			if errors.Is(source.err, errProcessUnavailable) {
				status = errProcessUnavailable.Error()
			}
			if errors.Is(source.err, errClaudeNotFound) {
				status = "Claude Code not installed or not found"
			}
			var address codexAddressError
			if errors.As(source.err, &address) {
				status = address.Error()
			}
			result.Unavailable = append(result.Unavailable, status)
			continue
		}
		for _, session := range source.rows {
			if session.ID == "" {
				continue
			}
			key := session.key()
			if _, exists := observed[key]; exists {
				ambiguous[key] = true
			}
			observed[key] = session
		}
	}
	for key := range ambiguous {
		delete(observed, key)
	}
	slices.Sort(result.Unavailable)
	linked := make(map[sessionKey]bool)
	shown := make(map[sessionKey]bool)
	for i := range rows {
		r := &rows[i]
		if r.Done || r.RequestOnly {
			continue
		}
		picks, err := readPicks(ctx, d, r.ID)
		if err != nil {
			result.ChoiceError = "Could not read your saved session links."
		}
		r.applySessions(picks, observed, evidence, ambiguous, linked, shown)
	}
	for key, session := range observed {
		if linked[key] {
			continue
		}
		if shown[key] {
			// A terminal link can display this session without linking it.
			session.LinkOnly = true
		} else if session.primary.id != "" && observed[session.primary].ID != "" {
			if session.Source != "Minerva terminals" {
				continue
			}
			// The agent represents this terminal on the board. Keep the
			// terminal identity available for a link that can outlive it.
			session.LinkOnly = true
		}
		result.Unassigned = append(result.Unassigned, session)
	}
	slices.SortFunc(result.Unassigned, func(a, b sessionView) int {
		return strings.Compare(a.Source+"\x00"+a.Name+"\x00"+a.ID, b.Source+"\x00"+b.Name+"\x00"+b.ID)
	})
	return result
}

func (r *row) applySessions(picks []sessionRef, observed map[sessionKey]sessionView,
	evidence map[string]sourceRead, ambiguous, linked, shown map[sessionKey]bool) {
	r.Picks = picks
	confirmed := make(map[sessionKey]bool)
	displayed := make(map[sessionKey]int)
	presentPeople := make(map[string]bool)
	anyRunning, allAbsent := false, true
	for _, ref := range append(slices.Clone(picks), r.SessionRefs...) {
		key := ref.key()
		if ref.ID == "" || ref.Source == "" || confirmed[key] {
			continue
		}
		confirmed[key] = true
		view, seen := observed[key]
		if seen && ref.verifiable() {
			linked[key] = true
			allAbsent = false
			if ref.provesRunning() {
				anyRunning = true
				presentPeople[ref.Who] = true
			}
			changed := (ref.Name != "" && view.Name != "" && ref.Name != view.Name) ||
				(ref.Folder != "" && view.Folder != "" && ref.Folder != view.Folder)
			// Use the matched session for display and retain the saved link.
			if view.primary.source == "Claude Code" {
				if matched, ok := observed[view.primary]; ok {
					view = matched
				}
			}
			shown[view.displayKey()] = true
			view.confirmedLink, view.Changed, view.Who = true, changed, ref.Who
		} else {
			view = sessionView{sessionRef: ref, State: "Unknown"}
			source, known := evidence[ref.Source]
			if known && source.err == nil && !ambiguous[key] && ref.Source != "Codex" && ref.verifiable() {
				continue
			}
			allAbsent = false
		}
		display := view.displayKey()
		if index, exists := displayed[display]; !exists {
			displayed[display] = len(r.Sessions)
			r.Sessions = append(r.Sessions, view)
		} else {
			changed := r.Sessions[index].Changed || view.Changed
			if view.confirmedLink && key == display {
				// Prefer the direct link's details when both links show this agent.
				r.Sessions[index] = view
			}
			r.Sessions[index].Changed = changed
		}
	}
	for _, who := range r.Who {
		if !presentPeople[who] {
			r.Unconfirmed = append(r.Unconfirmed, who)
		}
	}
	if r.Group == "Nobody on it" && anyRunning {
		r.Group = "Being worked on"
	}
	if r.Group == "Being worked on" && len(confirmed) > 0 && allAbsent {
		r.Group = "Nobody on it"
	}
}

// Owner picks are UI preferences, keyed by the exact desk, record and session.
// A pick never rewrites the Docket record or its content token.
func pickDirectory(d desk, id string) (string, error) {
	base, err := os.UserConfigDir()
	if err != nil {
		return "", fmt.Errorf("find Secretary preferences: %w", err)
	}
	scope := sha256.Sum256([]byte(d.Path + "\x00" + id))
	return filepath.Join(base, "Minerva", "secretary", "links", fmt.Sprintf("%x", scope)), nil
}

func readPicks(ctx context.Context, d desk, id string) ([]sessionRef, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	dir, err := pickDirectory(d, id)
	if err != nil {
		return nil, err
	}
	files, err := os.ReadDir(dir)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var picks []sessionRef
	for _, file := range files {
		if err := ctx.Err(); err != nil {
			return picks, err
		}
		if !file.Type().IsRegular() || filepath.Ext(file.Name()) != ".json" {
			continue
		}
		data, err := os.ReadFile(filepath.Join(dir, file.Name()))
		if os.IsNotExist(err) {
			continue
		}
		if err != nil {
			return nil, err
		}
		var pick sessionRef
		if err := json.Unmarshal(data, &pick); err != nil {
			return nil, err
		}
		picks = append(picks, pick)
	}
	return picks, nil
}

func (s *server) changeLink(ctx context.Context, action boardAction) error {
	d, item, err := s.checkedItem(ctx, action)
	if err != nil {
		return err
	}
	if item.Status == "done" {
		return fmt.Errorf("Reopen the work before changing its session links")
	}
	pick := action.Session
	dir, err := pickDirectory(d, item.ID)
	if err != nil {
		return err
	}
	identity := pick.Source + "\x00" + pick.ID
	if pick.Instance != "" {
		identity += "\x00" + pick.Instance
	}
	key := sha256.Sum256([]byte(identity))
	path := filepath.Join(dir, fmt.Sprintf("%x.json", key))
	if action.Unlink {
		if err := ctx.Err(); err != nil {
			return err
		}
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return fmt.Errorf("remove the saved session link: %w", err)
		}
		return nil
	}
	if pick.Who != "" && !slices.Contains(item.row(d).Who, pick.Who) {
		return fmt.Errorf("Choose a person on the current record")
	}
	if !pick.verifiable() {
		return fmt.Errorf("The selected session has no verified instance")
	}
	snapshot := s.observe(ctx)
	source, supported := snapshot[pick.Source]
	if !supported || (source.err != nil && !errors.Is(source.err, errCodexPartial)) {
		return fmt.Errorf("The selected session source is unavailable")
	}
	var match []sessionRef
	for _, seen := range source.rows {
		if seen.key() == pick.key() {
			match = append(match, seen.sessionRef)
		}
	}
	if len(match) != 1 {
		return fmt.Errorf("The selected session is no longer uniquely visible")
	}
	ref := match[0]
	ref.Who = pick.Who
	return savePick(ctx, dir, path, ref)
}

func savePick(ctx context.Context, dir, path string, pick sessionRef) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	file, err := os.CreateTemp(dir, ".pick-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	writeErr := json.NewEncoder(file).Encode(pick)
	closeErr := file.Close()
	if writeErr != nil {
		return writeErr
	}
	if closeErr != nil {
		return closeErr
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := os.Rename(file.Name(), path); err != nil {
		return fmt.Errorf("save the session link: %w", err)
	}
	return nil
}
