package main

import (
	"context"
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

func wakeClaude(ctx context.Context, request workRequest, messageID, message string) string {
	const peerTag = "cross-session-message"
	if !filepath.IsAbs(request.Socket) || strings.Contains(message, peerTag) {
		return wakeUnsent
	}
	info, err := os.Lstat(request.Socket)
	if err != nil || info.Mode()&os.ModeSocket == 0 {
		return wakeUnsent
	}
	sessions, err := readClaudeSessions(ctx)
	if err != nil {
		return wakeUnsent
	}
	pid := 0
	for _, session := range sessions {
		if session.ID == request.Session.ID {
			if session.PID <= 0 || pid != 0 {
				return wakeUnsent
			}
			pid = session.PID
		}
	}
	if pid == 0 {
		return wakeUnsent
	}
	var dialer net.Dialer
	connection, err := dialer.DialContext(ctx, "unix", request.Socket)
	if err != nil {
		return wakeUnsent
	}
	defer connection.Close()
	unix, ok := connection.(*net.UnixConn)
	if !ok {
		return wakeUnsent
	}
	raw, err := unix.SyscallConn()
	if err != nil {
		return wakeUnsent
	}
	var peer *syscall.Ucred
	var peerErr error
	if err := raw.Control(func(fd uintptr) {
		peer, peerErr = syscall.GetsockoptUcred(int(fd), syscall.SOL_SOCKET, syscall.SO_PEERCRED)
	}); err != nil || peerErr != nil || peer == nil || int(peer.Pid) != pid || int(peer.Uid) != os.Getuid() {
		return wakeUnsent
	}
	stop := context.AfterFunc(ctx, func() { connection.Close() })
	defer stop()
	if ctx.Err() != nil {
		return wakeUnsent
	}
	// Claude's existing local inbox protocol consumes one newline-delimited
	// frame and closes without a delivery acknowledgement.
	content := "<" + peerTag + " from-name=\"secretary\">\n" + message + "\n</" + peerTag + ">"
	if err := json.NewEncoder(connection).Encode(map[string]any{
		"type": "user", "session_id": request.Session.ID, "msg_id": messageID, "priority": "next",
		"message": map[string]string{"role": "user", "content": content},
	}); err != nil {
		return wakeUnknown
	}
	return wakeSent
}
