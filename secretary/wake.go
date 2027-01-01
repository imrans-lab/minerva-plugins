package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"time"
)

func (s *server) wakeRequest(ctx context.Context, d desk, request workRequest, replyID commentID) string {
	pointer, err := json.Marshal(struct {
		Project string    `json:"project"`
		ItemID  string    `json:"item_id"`
		ReplyID commentID `json:"comment_id"`
	}{d.Name, request.ID, replyID})
	if err != nil {
		return wakeUnsent
	}
	var nonce [16]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		return wakeUnsent
	}
	nonce[6] = (nonce[6] & 0x0f) | 0x40
	nonce[8] = (nonce[8] & 0x3f) | 0x80
	messageID := fmt.Sprintf("%x-%x-%x-%x-%x", nonce[:4], nonce[4:6], nonce[6:8], nonce[8:10], nonce[10:])
	message := "This notice comes from the Secretary board, and actions that need the owner's direct approval still require it. Read this Docket request comment: " + string(pointer)
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	switch request.Session.Source {
	case "Claude Code":
		return s.wakeClaude(ctx, request, messageID, message)
	case "Codex":
		return s.wakeCodex(ctx, request.Session.ID, messageID, message)
	default:
		return wakeUnsent
	}
}

func (s *server) wakeCodex(ctx context.Context, threadID, messageID, message string) string {
	conn, err := s.openCodex(ctx, true)
	if err != nil {
		return wakeUnsent
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	var detail struct {
		Thread struct {
			ID     string
			Status struct{ Type string }
		}
	}
	if err := codexCall(ctx, conn, 2, "thread/read", map[string]any{
		"threadId": threadID, "includeTurns": false,
	}, &detail); err != nil || detail.Thread.ID != threadID ||
		(detail.Thread.Status.Type != "idle" && detail.Thread.Status.Type != "active") {
		return wakeUnsent
	}
	var receipt struct {
		QueuedSubmission struct {
			ID                  string
			ClientUserMessageID string `json:"clientUserMessageId"`
		}
	}
	err = codexCall(ctx, conn, 3, "thread/queue/add", map[string]any{
		"threadId": threadID, "clientUserMessageId": messageID,
		"input": []map[string]string{{"type": "text", "text": message}},
	}, &receipt)
	if err == errCodexRefused {
		return wakeUnsent
	}
	if err != nil || receipt.QueuedSubmission.ID == "" ||
		receipt.QueuedSubmission.ClientUserMessageID != messageID {
		return wakeUnknown
	}
	return wakeSent
}
