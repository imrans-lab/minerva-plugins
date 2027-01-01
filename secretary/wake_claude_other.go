//go:build !linux

package main

import "context"

func wakeClaude(_ context.Context, _ workRequest, _, _ string) string {
	return wakeUnsent
}
