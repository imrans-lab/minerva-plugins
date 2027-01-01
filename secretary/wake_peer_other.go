//go:build !linux && !darwin

package main

import "errors"

const claudeWakes = false

func socketPeer(int) (pid, uid int, err error) {
	return 0, 0, errors.ErrUnsupported
}
