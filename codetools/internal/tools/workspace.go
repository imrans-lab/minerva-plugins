package tools

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// ChatWorkspace comes from the Minerva host's tools/call metadata. Tool models
// supply paths, while the host supplies the chat identity and default folder.
type ChatWorkspace struct {
	ChatID    string `json:"chat_id"`
	Directory string `json:"directory"`
}

type cwdOverride struct {
	workspace string
	directory string
}

func (r *Registry) workspaceDirectory(scope ChatWorkspace) (string, string, error) {
	if override, ok := r.cwdOverrides[scope.ChatID]; ok {
		if override.workspace == scope.Directory {
			return override.directory, "chat_cwd", nil
		}
		delete(r.cwdOverrides, scope.ChatID)
	}
	if scope.Directory != "" {
		if !filepath.IsAbs(scope.Directory) {
			return "", "", fmt.Errorf("chat workspace must be an absolute path")
		}
		return scope.Directory, "chat_workspace", nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", "", fmt.Errorf("resolve Codetools home directory: %w", err)
	}
	return home, "home", nil
}

func resolveWorkspacePath(path, base string) (string, error) {
	if path == "~" || strings.HasPrefix(path, "~/") || (filepath.Separator == '\\' && strings.HasPrefix(path, "~\\")) {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("expand %q: %w", path, err)
		}
		return filepath.Join(home, strings.TrimLeft(path[1:], "/\\")), nil
	}
	if filepath.IsAbs(path) || strings.HasPrefix(path, "user://") || strings.HasPrefix(path, "res://") {
		return path, nil
	}
	return strings.TrimRight(base, string(filepath.Separator)) + string(filepath.Separator) + path, nil
}

func (r *Registry) workspaceArguments(name string, params json.RawMessage, scope ChatWorkspace) (json.RawMessage, error) {
	var fields []string
	defaultPath := true
	switch name {
	case Glob.Name, Grep.Name, ListDirectory.Name:
		fields = []string{"path"}
	case Bash.Name:
		fields = []string{"cwd", "working_dir"}
	case Explore.Name, Validate.Name:
		fields = []string{"root", "path"}
	case Inspect.Name:
		fields = []string{"root", "path", "project_path"}
	case FileRead.Name, FileWrite.Name, FileEdit.Name, Cwd.Name:
		fields = []string{"path"}
		defaultPath = false
	default:
		return params, nil
	}
	args := make(map[string]json.RawMessage)
	if len(params) > 0 && string(params) != "null" {
		if err := json.Unmarshal(params, &args); err != nil {
			return nil, fmt.Errorf("invalid %s arguments: %w", name, err)
		}
	}
	base, source, err := r.workspaceDirectory(scope)
	if err != nil {
		return nil, err
	}
	if name == Cwd.Name {
		args["base_directory"] = json.RawMessage(quotedPath(base))
		args["base_source"] = json.RawMessage(quotedPath(source))
	}
	explicit := false
	for _, field := range fields {
		var path string
		if raw := args[field]; len(raw) > 0 {
			if err := json.Unmarshal(raw, &path); err != nil {
				return nil, fmt.Errorf("%s must be a path string: %w", field, err)
			}
		}
		if name == Cwd.Name && scope.ChatID == "" && (path != "" || (len(args[field]) > 0 && string(args[field]) != "null")) {
			return nil, fmt.Errorf("setting cwd requires a Minerva chat")
		}
		if path != "" {
			resolved, err := resolveWorkspacePath(path, base)
			if err != nil {
				return nil, err
			}
			args[field] = json.RawMessage(quotedPath(resolved))
			// Inspect may use a project path and a separate inspection store root.
			explicit = explicit || field != "project_path"
		}
	}
	if defaultPath && !explicit {
		args[fields[0]] = json.RawMessage(quotedPath(base))
	}
	return json.Marshal(args)
}

func quotedPath(path string) []byte {
	// JSON string encoding cannot fail for a string.
	value, _ := json.Marshal(path)
	return value
}

func (r *Registry) retainCwd(scope ChatWorkspace, result json.RawMessage) error {
	var envelope struct {
		Status    string `json:"status"`
		Artifacts []struct {
			Action    string `json:"action"`
			Directory string `json:"directory"`
		} `json:"artifacts"`
	}
	if err := json.Unmarshal(result, &envelope); err != nil {
		return fmt.Errorf("decode directory result: %w", err)
	}
	if envelope.Status == "ok" && len(envelope.Artifacts) == 1 {
		entry := envelope.Artifacts[0]
		if scope.ChatID != "" && entry.Action == "set" && filepath.IsAbs(entry.Directory) {
			r.cwdOverrides[scope.ChatID] = cwdOverride{scope.Directory, entry.Directory}
		}
	}
	return nil
}
