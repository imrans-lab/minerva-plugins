package main

import (
	"bytes"
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// The list helper is never a foreground harness, including when the plugin
// was started from a terminal and the scan runs while the helper is alive.
func detachListingHelper(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
}

type harnessProcess struct {
	pid, parent, group, terminal, foreground int
	start                                    string
	harness                                  string
}

func processSessions(ctx context.Context) ([]sessionView, error) {
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return nil, err
	}
	uid := uint32(os.Geteuid())
	claudePath, _ := claudeExecutable(ctx)
	claudeFile, _ := os.Stat(claudePath)
	processes := make(map[int]harnessProcess)
	byGroup := make(map[int]harnessProcess)
	for _, entry := range entries {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		pid, err := strconv.Atoi(entry.Name())
		if err != nil || pid <= 0 || !entry.IsDir() {
			continue
		}
		info, err := entry.Info()
		if err != nil || info.Sys().(*syscall.Stat_t).Uid != uid {
			continue
		}
		dir := filepath.Join("/proc", entry.Name())
		executable := filepath.Join(dir, "exe")
		target, err := os.Readlink(executable)
		if err != nil {
			continue
		}
		var harness string
		switch filepath.Base(target) {
		case "claude", "claude-code":
			harness = "Claude Code"
		case "codex", "codex-x86_64-unknown-linux-gnu", "codex-x86_64-unknown-linux-musl",
			"codex-aarch64-unknown-linux-gnu", "codex-aarch64-unknown-linux-musl":
			harness = "Codex"
		default:
			// Some native Claude installs have a version number as the filename.
			version := strings.Split(filepath.Base(target), ".")
			if claudeFile == nil || len(version) != 3 {
				continue
			}
			if installed, err := os.Stat(executable); err == nil && os.SameFile(claudeFile, installed) {
				harness = "Claude Code"
			} else {
				continue
			}
		}
		body, err := os.ReadFile(filepath.Join(dir, "stat"))
		if err != nil {
			continue
		}
		end := bytes.LastIndexByte(body, ')')
		if end < 0 {
			continue
		}
		fields := strings.Fields(string(body[end+1:]))
		if len(fields) < 20 || fields[0] == "Z" || fields[0] == "X" {
			continue
		}
		process := harnessProcess{pid: pid, start: fields[19], harness: harness}
		process.parent, _ = strconv.Atoi(fields[1])
		process.group, _ = strconv.Atoi(fields[2])
		process.terminal, _ = strconv.Atoi(fields[4])
		process.foreground, _ = strconv.Atoi(fields[5])
		processes[pid] = process
	}
	for _, process := range processes {
		// Listed sessions supply background programs. A foreground group is
		// useful evidence on its own and excludes headless servers and daemons.
		if process.terminal == 0 || process.group <= 0 || process.group != process.foreground ||
			processes[process.parent].harness == process.harness {
			continue
		}
		current := byGroup[process.group]
		if current.pid == 0 || process.pid == process.group ||
			(current.pid != current.group && process.pid < current.pid) {
			byGroup[process.group] = process
		}
	}
	boot := bootTime()
	rows := make([]sessionView, 0, len(byGroup))
	for _, process := range byGroup {
		var activity *localTime
		if boot > 0 {
			if ticks, err := strconv.ParseInt(process.start, 10, 64); err == nil {
				// /proc reports time in USER_HZ (100 on supported Linux builds).
				activity = displayTime(time.Unix(boot+ticks/100, 0))
			}
		}
		row := newSession("Harness programs", strconv.Itoa(process.pid), process.harness, "", "Observed in a terminal", nil)
		row.Instance, row.pid, row.group, row.harness = process.start, process.pid, process.group, process.harness
		row.Started = activity
		rows = append(rows, row)
	}
	return rows, nil
}

func bootTime() int64 {
	data, err := os.ReadFile("/proc/stat")
	if err != nil {
		return 0
	}
	for _, line := range strings.Split(string(data), "\n") {
		if value, ok := strings.CutPrefix(line, "btime "); ok {
			stamp, _ := strconv.ParseInt(value, 10, 64)
			return stamp
		}
	}
	return 0
}
