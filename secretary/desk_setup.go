package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strings"
)

type deskSetupNeeded struct {
	Path   string
	Create bool
}

func (d *deskSetupNeeded) Error() string {
	if d.Create {
		return "Desk file does not exist.\n" + d.Path
	}
	return "Desk file is not open in Docket.\n" + d.Path
}

func deskSetupFor(path string) error {
	info, err := os.Lstat(path)
	switch {
	case os.IsNotExist(err):
		return &deskSetupNeeded{Path: path, Create: true}
	case err != nil:
		return fmt.Errorf("Check the configured desk file: %w", err)
	case !info.Mode().IsRegular():
		return fmt.Errorf("Use an ordinary Docket file at %s", path)
	default:
		return &deskSetupNeeded{Path: path}
	}
}

func (s *server) setupDesk(ctx context.Context, action boardAction) error {
	_, err := s.resolveDesk(ctx)
	if err == nil {
		return fmt.Errorf("The configured desk is already open")
	}
	var needed *deskSetupNeeded
	if !errors.As(err, &needed) {
		return err
	}
	if action.Path != needed.Path || action.Create == nil {
		return fmt.Errorf("The configured desk changed. Refresh and try again")
	}
	if *action.Create != needed.Create {
		if *action.Create {
			return fmt.Errorf("The desk file already exists. Use Open desk")
		}
		return fmt.Errorf("The desk file is missing. Use Create desk")
	}
	dir := filepath.Dir(needed.Path)
	if err := checkPrivateDirectory(ctx, dir); err != nil {
		return err
	}
	if needed.Create {
		name := strings.TrimSuffix(filepath.Base(needed.Path), filepath.Ext(needed.Path))
		if name == "" || strings.EqualFold(name, "master") || !strings.EqualFold(filepath.Ext(needed.Path), ".dct") {
			return fmt.Errorf("Choose a .dct filename other than master.dct")
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		if err := os.MkdirAll(dir, 0700); err != nil {
			return fmt.Errorf("Create the desk folder: %w", err)
		}
		if _, err := os.Lstat(needed.Path); err == nil {
			return fmt.Errorf("The desk file already exists. Use Open desk")
		} else if !os.IsNotExist(err) {
			return fmt.Errorf("Check the configured desk file: %w", err)
		}
	} else if err := checkDeskHeader(needed.Path); err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	var opened desk
	if err := s.docket(ctx, "project_add", map[string]any{
		"path": needed.Path, "mode": "durable", "create": needed.Create,
	}, &opened); err != nil {
		return fmt.Errorf("Could not open the desk in Docket: %w", err)
	}
	if filepath.Clean(opened.Path) != needed.Path || opened.Storage != "durable" ||
		opened.Generation == "" || opened.Name == "" || strings.EqualFold(opened.Name, "master") {
		return fmt.Errorf("Docket did not confirm the configured durable desk")
	}
	return nil
}

func checkDeskHeader(path string) error {
	file, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("Read the configured desk file: %w", err)
	}
	defer file.Close()
	lines := bufio.NewScanner(file)
	unsupported := errors.New("Secretary opens current durable Docket files only. Open this file in Docket directly")
	// Docket reads these keys case-sensitively. Go's struct decoder does not.
	var header map[string]any
	if !lines.Scan() || json.Unmarshal(lines.Bytes(), &header) != nil {
		return unsupported
	}
	counter, hasCounter := header["counter"].(float64)
	prefix, _ := header["id_prefix"].(string)
	project, _ := header["project"].(string)
	storage, hasStorage := header["project_storage_mode"]
	if header["_type"] != "meta" || header["version"] != "2.0.0" ||
		!hasCounter || counter < 0 || math.Trunc(counter) != counter || strings.TrimSpace(prefix) == "" ||
		(hasStorage && storage != "" && storage != "durable") {
		return unsupported
	}
	name := strings.TrimSuffix(filepath.Base(path), filepath.Ext(path))
	if strings.EqualFold(project, "master") || (project == "" && strings.EqualFold(name, "master")) {
		return fmt.Errorf("Choose a private desk project other than master")
	}
	return nil
}

func checkPrivateDirectory(ctx context.Context, dir string) error {
	checkedResolved := false
	for {
		if err := ctx.Err(); err != nil {
			return err
		}
		if _, err := os.Lstat(filepath.Join(dir, ".git")); err == nil {
			return fmt.Errorf("Choose a desk file outside the Git checkout at %s", dir)
		} else if !os.IsNotExist(err) {
			return fmt.Errorf("Check that the desk folder is private: %w", err)
		}
		if !checkedResolved {
			// For a new folder, inspect the nearest existing ancestor before mkdir.
			resolved, err := filepath.EvalSymlinks(dir)
			if err == nil {
				checkedResolved = true
				if resolved != dir {
					if err := checkPrivateDirectory(ctx, resolved); err != nil {
						return err
					}
				}
			} else if !os.IsNotExist(err) {
				return fmt.Errorf("Resolve the desk folder: %w", err)
			}
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return nil
		}
		dir = parent
	}
}
