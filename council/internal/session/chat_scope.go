package session

import "strings"

// The last resumable turn for a chat. The generation pins the run to the
// document that was loaded when the turn began. Fields are guarded by Store.mu.
type chatOperation struct {
	token      string
	generation uint64
	requestID  string
	run        chatRun
	unsent     string
	note       func(map[string]any) string
	cancelled  bool
}

func (op *chatOperation) recordedRun(store *Store) chatRun {
	if op.run.runID != "" {
		return op.run
	}
	// run.start records its reply under the lock before it waits for the models.
	reply := store.ledger[op.requestID]
	return chatRun{sessionID: str(reply.Payload["session_id"]), runID: str(reply.Payload["run_id"])}
}

// A chat turn spans commands and waits without holding the store lock. Its
// scope pins commands to the original document and lets cancel reach setup
// before a durable run exists.
type chatScope struct {
	*Store
	chatID     string
	generation uint64
	cancelled  bool // protected by Store.mu
	operation  *chatOperation
}

func (s *Store) beginChat(chatID string, cancel bool) *chatScope {
	return s.beginChatOperation(ChatTurn{ChatID: chatID}, cancel)
}

// ReserveChatTurn records a token at protocol ingress, before a later Stop
// can be dispatched on a different goroutine.
func (s *Store) ReserveChatTurn(chatID, token string) {
	chatID = strings.TrimSpace(chatID)
	if token == "" || !idPattern.MatchString(chatID) {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if op := s.chatOperations[chatID]; op == nil || op.token != token {
		if s.chatOperations == nil {
			s.chatOperations = make(map[string]*chatOperation)
		}
		s.chatOperations[chatID] = &chatOperation{token: token, generation: s.generation}
	}
}

func (s *Store) beginChatOperation(turn ChatTurn, cancel bool) *chatScope {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.chatActive == nil {
		s.chatActive = make(map[*chatScope]struct{})
	}
	chatID, token := turn.ChatID, turn.OperationToken
	op := s.chatOperations[chatID]
	if !cancel && !turn.Resume && token == "" {
		delete(s.chatOperations, chatID)
	}
	if op != nil && op.token != token {
		op = nil
	}
	if cancel {
		if op != nil && op.generation == s.generation {
			op.cancelled = true
		}
		for active := range s.chatActive {
			if active.chatID == chatID && active.generation == s.generation &&
				(token == "" || op != nil && active.operation == op) {
				active.cancelled = true
			}
		}
	}
	scope := &chatScope{
		Store: s, chatID: chatID, generation: s.generation, operation: op,
		cancelled: !cancel && !turn.Resume && op != nil && op.cancelled,
	}
	s.chatActive[scope] = struct{}{}
	return scope
}

func (s *chatScope) close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.chatActive, s)
}

// guard runs under the dispatcher lock before command application. Revision
// retries may follow panel edits, never document replacements.
func (s *chatScope) guard(req *Request) *Failure {
	if s.generation != s.Store.generation {
		return fail(CodeStaleRevision, "The Council document changed during this chat turn. Ask again in the intended document.", false)
	}
	if s.cancelled {
		return fail(CodeCancelled, "This chat turn was cancelled before its next command committed.", false)
	}
	if req.Command == "run.start" {
		record, _ := findByID(s.snapshot["sessions"], "session_id", str(req.Payload["session_id"]))
		if record != nil {
			binding := obj(record["chat_binding"])
			if str(binding["chat_id"]) != s.chatID || str(binding["project_id"]) != s.projectID() {
				return fail(CodeMissingChat, "The session's chat binding changed during this turn. Ask again.", false)
			}
			for _, value := range arr(record["runs"]) {
				if !restingStatus(str(obj(value)["status"])) {
					return fail(CodeStaleRevision, "This session already has a round running. Wait for it before asking again.", false)
				}
			}
		}
		if s.operation != nil {
			s.operation.requestID = req.RequestID
		}
	}
	return nil
}
