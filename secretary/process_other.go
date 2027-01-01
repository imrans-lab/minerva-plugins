//go:build !linux

package main

import "context"

func processSessions(context.Context) ([]sessionView, error) {
	return nil, errProcessUnavailable
}
