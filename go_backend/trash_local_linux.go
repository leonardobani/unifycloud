//go:build linux && !android

package main

import (
	"fmt"
	"io"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

func isLinuxLocalTrashSupported() bool {
	return true
}

func resolveLinuxTrashDir() (string, error) {
	if xdg := strings.TrimSpace(os.Getenv("XDG_DATA_HOME")); xdg != "" {
		return filepath.Join(xdg, "Trash"), nil
	}
	home, err := os.UserHomeDir()
	if err != nil || strings.TrimSpace(home) == "" {
		return "", fmt.Errorf("cannot resolve user home directory for Trash")
	}
	return filepath.Join(home, ".local", "share", "Trash"), nil
}

func ensureLinuxTrashSubdirs() (filesDir, infoDir string, err error) {
	base, err := resolveLinuxTrashDir()
	if err != nil {
		return "", "", err
	}
	filesDir = filepath.Join(base, "files")
	infoDir = filepath.Join(base, "info")
	if err := os.MkdirAll(filesDir, 0o700); err != nil {
		return "", "", err
	}
	if err := os.MkdirAll(infoDir, 0o700); err != nil {
		return "", "", err
	}
	return filesDir, infoDir, nil
}

func isInsideLinuxTrashDir(absPath string) bool {
	base, err := resolveLinuxTrashDir()
	if err != nil {
		return false
	}
	cleanBase := filepath.Clean(base)
	cleanTarget := filepath.Clean(absPath)
	return cleanTarget == cleanBase || strings.HasPrefix(cleanTarget, cleanBase+string(filepath.Separator))
}

func encodeTrashInfoPath(absPath string) string {
	parts := strings.Split(filepath.ToSlash(absPath), "/")
	for i, p := range parts {
		parts[i] = url.PathEscape(p)
	}
	return strings.Join(parts, "/")
}

func parseTrashInfoFile(raw []byte) (origPath string, deletionTime string, err error) {
	inSection := false
	for _, line := range strings.Split(string(raw), "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			inSection = (line == "[Trash Info]")
			continue
		}
		if !inSection {
			continue
		}
		if strings.HasPrefix(line, "Path=") {
			escaped := strings.TrimPrefix(line, "Path=")
			unescaped, uErr := url.PathUnescape(escaped)
			if uErr == nil {
				origPath = unescaped
			} else {
				origPath = escaped
			}
		} else if strings.HasPrefix(line, "DeletionDate=") {
			rawDate := strings.TrimPrefix(line, "DeletionDate=")
			if t, pErr := time.Parse("2006-01-02T15:04:05", rawDate); pErr == nil {
				deletionTime = t.UTC().Format(time.RFC3339)
			} else if t, pErr := time.Parse(time.RFC3339, rawDate); pErr == nil {
				deletionTime = t.UTC().Format(time.RFC3339)
			} else {
				deletionTime = rawDate
			}
		}
	}
	if origPath == "" {
		return "", "", fmt.Errorf("missing Path in .trashinfo")
	}
	return origPath, deletionTime, nil
}

func copyPathRecursiveForTrash(src, dst string) error {
	fi, err := os.Lstat(src)
	if err != nil {
		return err
	}
	if fi.Mode()&os.ModeSymlink != 0 {
		target, err := os.Readlink(src)
		if err != nil {
			return err
		}
		return os.Symlink(target, dst)
	}
	if fi.IsDir() {
		if err := os.MkdirAll(dst, fi.Mode().Perm()); err != nil {
			return err
		}
		entries, err := os.ReadDir(src)
		if err != nil {
			return err
		}
		for _, entry := range entries {
			if err := copyPathRecursiveForTrash(filepath.Join(src, entry.Name()), filepath.Join(dst, entry.Name())); err != nil {
				return err
			}
		}
		return nil
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, fi.Mode().Perm())
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

func moveLocalPathCrossDevice(src, dst string) error {
	if err := os.Rename(src, dst); err == nil {
		return nil
	}
	if err := copyPathRecursiveForTrash(src, dst); err != nil {
		_ = os.RemoveAll(dst)
		return err
	}
	return os.RemoveAll(src)
}

func moveLocalPathToOSTrash(absPath string) error {
	cleanAbs := filepath.Clean(absPath)
	if _, err := os.Lstat(cleanAbs); err != nil {
		return err
	}
	filesDir, infoDir, err := ensureLinuxTrashSubdirs()
	if err != nil {
		return err
	}
	baseName := filepath.Base(cleanAbs)
	ext := filepath.Ext(baseName)
	stem := strings.TrimSuffix(baseName, ext)

	var trashName string
	var infoPath string
	var infoFile *os.File

	for i := 0; i < 1000; i++ {
		candidate := baseName
		if i > 0 {
			candidate = fmt.Sprintf("%s.%d%s", stem, i+1, ext)
		}
		dstCheck := filepath.Join(filesDir, candidate)
		if _, statErr := os.Lstat(dstCheck); statErr == nil {
			continue
		}
		candidateInfo := filepath.Join(infoDir, candidate+".trashinfo")
		f, openErr := os.OpenFile(candidateInfo, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o600)
		if openErr != nil {
			if os.IsExist(openErr) {
				continue
			}
			return openErr
		}
		trashName = candidate
		infoPath = candidateInfo
		infoFile = f
		break
	}
	if infoFile == nil {
		return fmt.Errorf("could not allocate unique Trash name for %q", baseName)
	}

	nowStr := time.Now().Format("2006-01-02T15:04:05")
	content := fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=%s\n", encodeTrashInfoPath(cleanAbs), nowStr)
	if _, err := infoFile.WriteString(content); err != nil {
		infoFile.Close()
		_ = os.Remove(infoPath)
		return err
	}
	if err := infoFile.Close(); err != nil {
		_ = os.Remove(infoPath)
		return err
	}

	dstPath := filepath.Join(filesDir, trashName)
	if err := moveLocalPathCrossDevice(cleanAbs, dstPath); err != nil {
		_ = os.Remove(infoPath)
		return err
	}
	return nil
}

func listLocalOSTrashItems(mem *MemoryStorage, remote string) (TrashListResponse, error) {
	filesDir, infoDir, err := ensureLinuxTrashSubdirs()
	if err != nil {
		return TrashListResponse{}, err
	}
	entries, err := os.ReadDir(infoDir)
	if err != nil {
		return TrashListResponse{}, err
	}

	rootFilter := ""
	if mem != nil {
		if r, ok := mem.GetValue(remote, "root"); ok {
			clean := filepath.Clean(strings.TrimSpace(r))
			if clean != "" && clean != "." && clean != "/" {
				rootFilter = clean
			}
		}
	}

	items := make([]TrashItem, 0, len(entries))
	for _, entry := range entries {
		if len(items) >= trashMaxItems {
			break
		}
		infoName := entry.Name()
		if entry.IsDir() || !strings.HasSuffix(infoName, ".trashinfo") {
			continue
		}
		trashID := strings.TrimSuffix(infoName, ".trashinfo")
		if !isValidTrashEntryID(trashID) {
			continue
		}
		rawInfo, readErr := os.ReadFile(filepath.Join(infoDir, infoName))
		if readErr != nil {
			continue
		}
		origPath, delTime, parseErr := parseTrashInfoFile(rawInfo)
		if parseErr != nil {
			continue
		}
		if rootFilter != "" && !strings.HasPrefix(filepath.Clean(origPath), rootFilter+string(filepath.Separator)) && filepath.Clean(origPath) != rootFilter {
			continue
		}
		filePath := filepath.Join(filesDir, trashID)
		fi, statErr := os.Lstat(filePath)
		if statErr != nil {
			continue
		}
		modTime := fi.ModTime().UTC().Format(time.RFC3339)
		if delTime == "" {
			delTime = modTime
		}
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "local",
			ID:                   trashID,
			Name:                 filepath.Base(origPath),
			OriginalPath:         origPath,
			IsDir:                fi.IsDir(),
			Size:                 fi.Size(),
			ModTime:              modTime,
			TrashedTime:          delTime,
			CanRestore:           true,
			CanDeletePermanently: true,
		})
	}
	sort.Slice(items, func(i, j int) bool {
		return items[i].TrashedTime > items[j].TrashedTime
	})
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
	}, nil
}

func restoreLocalOSTrashItem(itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid local trash item ID")
	}
	filesDir, infoDir, err := ensureLinuxTrashSubdirs()
	if err != nil {
		return err
	}
	infoPath := filepath.Join(infoDir, itemID+".trashinfo")
	srcPath := filepath.Join(filesDir, itemID)
	rawInfo, err := os.ReadFile(infoPath)
	if err != nil {
		return fmt.Errorf("trash item metadata not found: %w", err)
	}
	origPath, _, err := parseTrashInfoFile(rawInfo)
	if err != nil {
		return err
	}
	target := filepath.Clean(origPath)
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return err
	}
	if _, statErr := os.Lstat(target); statErr == nil {
		ext := filepath.Ext(target)
		stem := strings.TrimSuffix(target, ext)
		for i := 1; i < 1000; i++ {
			suffix := " (restored)"
			if i > 1 {
				suffix = fmt.Sprintf(" (restored %d)", i)
			}
			candidate := stem + suffix + ext
			if _, cErr := os.Lstat(candidate); os.IsNotExist(cErr) {
				target = candidate
				break
			}
		}
	}
	if err := moveLocalPathCrossDevice(srcPath, target); err != nil {
		return fmt.Errorf("failed to restore item: %w", err)
	}
	_ = os.Remove(infoPath)
	return nil
}

func deleteLocalOSTrashItem(itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid local trash item ID")
	}
	filesDir, infoDir, err := ensureLinuxTrashSubdirs()
	if err != nil {
		return err
	}
	if err := os.RemoveAll(filepath.Join(filesDir, itemID)); err != nil {
		return err
	}
	_ = os.Remove(filepath.Join(infoDir, itemID+".trashinfo"))
	return nil
}

func emptyLocalOSTrash() error {
	filesDir, infoDir, err := ensureLinuxTrashSubdirs()
	if err != nil {
		return err
	}
	var firstErr error
	if entries, rErr := os.ReadDir(filesDir); rErr == nil {
		for _, e := range entries {
			if err := os.RemoveAll(filepath.Join(filesDir, e.Name())); err != nil && firstErr == nil {
				firstErr = err
			}
		}
	}
	if entries, rErr := os.ReadDir(infoDir); rErr == nil {
		for _, e := range entries {
			if err := os.RemoveAll(filepath.Join(infoDir, e.Name())); err != nil && firstErr == nil {
				firstErr = err
			}
		}
	}
	return firstErr
}
