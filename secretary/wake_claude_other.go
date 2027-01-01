//go:build !linux

package main

import "context"

func (s *server) wakeClaude(_ context.Context, _ workRequest, _, _ string) string {
	return wakeUnsent
}
