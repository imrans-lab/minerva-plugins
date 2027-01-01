//go:build !linux

package main

import (
	"context"
	"os/exec"
)

func detachListingHelper(*exec.Cmd) {}

func processSessions(context.Context) ([]sessionView, error) {
	return nil, errProcessUnavailable
}
