package main

/*
#include <stdlib.h>
static inline void uc_free_cstr(char *p) { free(p); }
*/
import "C"

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	rclonebisync "github.com/rclone/rclone/cmd/bisync"
	"github.com/rclone/rclone/cmd/bisync/bilib"
	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/accounting"
	"github.com/rclone/rclone/fs/cache"
	"github.com/rclone/rclone/fs/config"
	"github.com/rclone/rclone/fs/config/configfile"
	"github.com/rclone/rclone/fs/config/obscure"
	"github.com/rclone/rclone/fs/fserrors"
	"github.com/rclone/rclone/fs/operations"
	"github.com/rclone/rclone/fs/rc"
	rclonesync "github.com/rclone/rclone/fs/sync"

	// Compile in all Rclone backends (MEGA, Proton Drive, pCloud, Box, Filen,
	// Koofr, B2, FTP, SMB, Yandex, iCloud, Azure, GCS, Storj, Seafile, etc.)
	_ "github.com/rclone/rclone/backend/all"
)

// Response represents a standard JSON response wrapper for FFI calls.
type Response struct {
	Success bool        `json:"success"`
	Error   string      `json:"error,omitempty"`
	Data    interface{} `json:"data,omitempty"`
}

func ResponseError(err error) Response {
	return Response{
		Success: false,
		Error:   err.Error(),
	}
}

func ResponseSuccess(data interface{}) Response {
	return Response{
		Success: true,
		Data:    data,
	}
}

// RemoteInfo describes a configured cloud remote.
type RemoteInfo struct {
	Name           string `json:"name"`
	Type           string `json:"type"`
	Description    string `json:"description,omitempty"`
	Remote         string `json:"remote,omitempty"`
	SupportsShared bool   `json:"supports_shared,omitempty"`
	SupportsTrash  bool   `json:"supports_trash,omitempty"`
}

// BackendOptionExample represents a selectable example/preset value for an rclone option.
type BackendOptionExample struct {
	Value    string `json:"value"`
	Help     string `json:"help,omitempty"`
	Provider string `json:"provider,omitempty"`
}

// BackendOptionInfo describes a single configurable option exposed by an rclone backend.
type BackendOptionInfo struct {
	Name         string                 `json:"name"`
	Help         string                 `json:"help,omitempty"`
	DefaultValue string                 `json:"default_value,omitempty"`
	Required     bool                   `json:"required,omitempty"`
	IsPassword   bool                   `json:"is_password,omitempty"`
	Advanced     bool                   `json:"advanced,omitempty"`
	Sensitive    bool                   `json:"sensitive,omitempty"`
	Exclusive    bool                   `json:"exclusive,omitempty"`
	Provider     string                 `json:"provider,omitempty"`
	ValueType    string                 `json:"value_type,omitempty"`
	Examples     []BackendOptionExample `json:"examples,omitempty"`
}

// BackendInfo describes a compiled-in rclone backend and its configurator schema.
type BackendInfo struct {
	Name        string              `json:"name"`
	Description string              `json:"description,omitempty"`
	HasOAuth    bool                `json:"has_oauth,omitempty"`
	Options     []BackendOptionInfo `json:"options,omitempty"`
}

// FileItem describes a file or directory item returned by ListDirectory or Search.
type FileItem struct {
	Name          string `json:"name"`
	Path          string `json:"path"`
	IsDir         bool   `json:"is_dir"`
	Size          int64  `json:"size"`
	ModTime       string `json:"mod_time"`
	MimeType      string `json:"mime_type,omitempty"`
	ID            string `json:"id,omitempty"`
	Remote        string `json:"remote,omitempty"`
	RemoteDriveID string `json:"remote_drive_id,omitempty"`
	WebURL        string `json:"web_url,omitempty"`
	SharedBy      string `json:"shared_by,omitempty"`
	CanWrite      bool   `json:"can_write,omitempty"`
	IsMounted     *bool  `json:"is_mounted,omitempty"`
}

// MemoryStorage implements config.Storage entirely in RAM to avoid saving plaintext files on disk.
type MemoryStorage struct {
	mu       sync.RWMutex
	sections map[string]map[string]string
}

func newMemoryStorage() *MemoryStorage {
	return &MemoryStorage{
		sections: make(map[string]map[string]string),
	}
}

func (s *MemoryStorage) GetSectionList() []string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	res := make([]string, 0, len(s.sections))
	for k := range s.sections {
		res = append(res, k)
	}
	return res
}

func (s *MemoryStorage) HasSection(section string) bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	_, ok := s.sections[section]
	return ok
}

func (s *MemoryStorage) DeleteSection(section string) {
	s.mu.Lock()
	delete(s.sections, section)
	s.mu.Unlock()
	invalidateOAuthClientCache(section)
}

func (s *MemoryStorage) GetKeyList(section string) []string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	sec, ok := s.sections[section]
	if !ok {
		return nil
	}
	res := make([]string, 0, len(sec))
	for k := range sec {
		res = append(res, k)
	}
	return res
}

const (
	// Default Google Drive export formats including link.html as a fallback so
	// unexportable Google Workspace items (My Maps, Forms, Sites, Jamboard, etc.)
	// appear in listings, search, server-side copy/move/delete, and sync without
	// breaking export/download of Docs, Sheets, Slides, or Drawings.
	defaultDriveExportFormats = "docx,xlsx,pptx,svg,link.html"
	driveLinkExtension        = ".link.html"
)

func (s *MemoryStorage) GetValue(section, key string) (string, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	sec, ok := s.sections[section]
	if !ok {
		return "", false
	}
	v, ok := sec[key]
	if (!ok || strings.TrimSpace(v) == "") &&
		key == "export_formats" &&
		strings.EqualFold(strings.TrimSpace(sec["type"]), "drive") {
		if legacy, hasLegacy := sec["formats"]; !hasLegacy || strings.TrimSpace(legacy) == "" {
			return defaultDriveExportFormats, true
		}
	}
	return v, ok
}

func (s *MemoryStorage) SetValue(section, key, value string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	sec, ok := s.sections[section]
	if !ok {
		sec = make(map[string]string)
		s.sections[section] = sec
	}
	sec[key] = value
}

func (s *MemoryStorage) ReplaceSection(section string, values map[string]string) {
	s.mu.Lock()
	copied := make(map[string]string, len(values))
	for k, v := range values {
		copied[k] = v
	}
	s.sections[section] = copied
	s.mu.Unlock()
	invalidateOAuthClientCache(section)
}

func (s *MemoryStorage) DeleteKey(section, key string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	sec, ok := s.sections[section]
	if !ok {
		return false
	}
	if _, ok := sec[key]; !ok {
		return false
	}
	delete(sec, key)
	return true
}

// SetValueIfSectionExists updates key only when section already exists,
// preventing background OAuth token refreshes from resurrecting deleted remotes.
func (s *MemoryStorage) SetValueIfSectionExists(section, key, value string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	sec, ok := s.sections[section]
	if !ok {
		return false
	}
	sec[key] = value
	return true
}

func (s *MemoryStorage) Load() error {
	return nil
}

func (s *MemoryStorage) Save() error {
	return nil
}

func hasControlNewline(s string) bool {
	return strings.ContainsAny(s, "\r\n")
}

func isValidRemoteName(name string) bool {
	if name == "" {
		return false
	}
	return !strings.ContainsAny(name, "[]:\r\n\t ")
}

func (s *MemoryStorage) Serialize() (string, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	var sb strings.Builder
	secNames := make([]string, 0, len(s.sections))
	for secName := range s.sections {
		secNames = append(secNames, secName)
	}
	sort.Strings(secNames)

	for _, secName := range secNames {
		if hasControlNewline(secName) || strings.ContainsAny(secName, "[]") {
			return "", fmt.Errorf("invalid remote section name")
		}
		secKeys := s.sections[secName]
		keyNames := make([]string, 0, len(secKeys))
		for k := range secKeys {
			keyNames = append(keyNames, k)
		}
		sort.Strings(keyNames)

		sb.WriteString(fmt.Sprintf("[%s]\n", secName))
		for _, k := range keyNames {
			v := secKeys[k]
			if hasControlNewline(k) || hasControlNewline(v) || strings.Contains(k, "=") {
				return "", fmt.Errorf("invalid INI key or value in section %q", secName)
			}
			sb.WriteString(fmt.Sprintf("%s = %s\n", k, v))
		}
		sb.WriteString("\n")
	}
	return sb.String(), nil
}

func (s *MemoryStorage) LoadFromIni(content string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.sections = make(map[string]map[string]string)

	currentSection := ""
	lines := strings.Split(content, "\n")
	for _, line := range lines {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") || strings.HasPrefix(line, ";") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			candidate := strings.TrimSpace(line[1 : len(line)-1])
			if isValidRemoteName(candidate) {
				currentSection = candidate
				if s.sections[currentSection] == nil {
					s.sections[currentSection] = make(map[string]string)
				}
			} else {
				currentSection = ""
			}
			continue
		}
		if currentSection != "" {
			parts := strings.SplitN(line, "=", 2)
			if len(parts) == 2 {
				k := strings.TrimSpace(parts[0])
				v := strings.TrimSpace(parts[1])
				if k != "" && !hasControlNewline(k) && !hasControlNewline(v) && !strings.Contains(k, "=") {
					s.sections[currentSection][k] = v
				}
			}
		}
	}

	return nil
}

var (
	memStorageMu      sync.RWMutex
	currentMemStorage *MemoryStorage
)

func getMemStorage() *MemoryStorage {
	memStorageMu.RLock()
	defer memStorageMu.RUnlock()
	return currentMemStorage
}

func ensureMemStorageInstalled() *MemoryStorage {
	memStorageMu.Lock()
	defer memStorageMu.Unlock()
	if currentMemStorage == nil {
		currentMemStorage = newMemoryStorage()
	}
	if config.Data() != currentMemStorage {
		config.SetData(currentMemStorage)
		config.LoadedData()
	}
	return currentMemStorage
}

func cJsonString(v interface{}) *C.char {
	b, err := json.Marshal(v)
	if err != nil {
		return C.CString(fmt.Sprintf(`{"success":false,"error":%q}`, err.Error()))
	}
	return C.CString(string(b))
}

func cResponse(resp Response) *C.char {
	return cJsonString(resp)
}

func safeCResponse(fn func() Response) (out *C.char) {
	defer func() {
		if r := recover(); r != nil {
			out = cResponse(ResponseError(fmt.Errorf("internal backend panic: %v", r)))
		}
	}()
	return cResponse(fn())
}

func deleteStatsGroup(group string) {
	if group == "" {
		return
	}
	if call := rc.Calls.Get("core/stats-delete"); call != nil {
		_, _ = call.Fn(context.Background(), rc.Params{"group": group})
	}
}

func containsDotDotSegment(p string) bool {
	norm := strings.ReplaceAll(strings.TrimSpace(p), `\`, "/")
	for _, seg := range strings.Split(norm, "/") {
		if seg == ".." {
			return true
		}
	}
	return false
}

func sanitizeRelativePath(p string) string {
	norm := strings.ReplaceAll(strings.TrimSpace(p), `\`, "/")
	cleaned := path.Clean("/" + norm)
	return strings.TrimPrefix(cleaned, "/")
}

func isLocalRemote(remote string) bool {
	remote = strings.TrimSpace(remote)
	if strings.EqualFold(remote, "local") {
		return true
	}
	if mem := getMemStorage(); mem != nil {
		t, ok := mem.GetValue(remote, "type")
		if ok && strings.EqualFold(strings.TrimSpace(t), "local") {
			return true
		}
	}
	return false
}

func isDriveRemote(remote string) bool {
	return isRemoteOfType(remote, "drive")
}

func isOneDriveRemote(remote string) bool {
	return isRemoteOfType(remote, "onedrive")
}

func isRemoteOfType(remote, expectedType string) bool {
	r := strings.TrimSpace(remote)
	if r == "" {
		return false
	}
	if idx := strings.Index(r, ":"); idx > 0 {
		r = strings.TrimSpace(r[:idx])
	}
	if idx := strings.Index(r, ","); idx > 0 {
		r = strings.TrimSpace(r[:idx])
	}
	if mem := getMemStorage(); mem != nil {
		t, ok := mem.GetValue(r, "type")
		if ok && strings.EqualFold(strings.TrimSpace(t), expectedType) {
			return true
		}
	}
	return false
}

// preserveDriveLinkExtension ensures renaming an unexportable Google Workspace
// linkObject (e.g. "Map.link.html" -> "New Map") keeps its ".link.html" suffix
// so rclone's drive.Fs.Move performs a clean server-side rename instead of
// returning fs.ErrorCantMove.
func preserveDriveLinkExtension(srcPath, dstPath string) string {
	if !strings.HasSuffix(strings.ToLower(srcPath), driveLinkExtension) {
		return dstPath
	}
	if strings.HasSuffix(dstPath, driveLinkExtension) {
		return dstPath
	}
	if strings.HasSuffix(strings.ToLower(dstPath), driveLinkExtension) {
		return dstPath[:len(dstPath)-len(driveLinkExtension)] + driveLinkExtension
	}
	return dstPath + driveLinkExtension
}

func isAndroid() bool {
	return runtime.GOOS == "android" || os.Getenv("ANDROID_DATA") != "" || os.Getenv("ANDROID_ROOT") != ""
}

func isWindowsDrivePath(p string) bool {
	return len(p) >= 2 &&
		((p[0] >= 'A' && p[0] <= 'Z') || (p[0] >= 'a' && p[0] <= 'z')) &&
		p[1] == ':'
}

func currentUserSuffix() string {
	if uid := os.Getuid(); uid >= 0 {
		return fmt.Sprintf("%d", uid)
	}
	return "win"
}

func splitRemoteOrLocalPath(remote, rawPath string) (dir string, name string, hasTrailingSlash bool) {
	trimmedRemote := strings.TrimSpace(remote)
	raw := strings.TrimSpace(rawPath)
	if trimmedRemote == "" && (strings.Contains(raw, `\`) || isWindowsDrivePath(raw)) {
		norm := strings.ReplaceAll(raw, `\`, "/")
		hasTrailingSlash = strings.HasSuffix(norm, "/")
		if isWindowsDrivePath(norm) {
			drive := norm[:2]
			rest := strings.TrimRight(norm[2:], "/")
			if rest == "" {
				return drive + "/", "", true
			}
			if hasTrailingSlash {
				if strings.HasPrefix(rest, "/") {
					return drive + rest, "", true
				}
				return drive + "/" + rest, "", true
			}
			d, f := path.Split(rest)
			if d == "" {
				return drive, f, false
			}
			return drive + d, f, false
		}
		if strings.HasPrefix(norm, "//") {
			rest := strings.TrimRight(norm[2:], "/")
			if hasTrailingSlash {
				return "//" + rest, "", true
			}
			d, f := path.Split(rest)
			return "//" + d, f, false
		}
		clean := strings.TrimRight(norm, "/")
		if hasTrailingSlash {
			return clean, "", true
		}
		d, f := path.Split(clean)
		return d, f, false
	}

	hasTrailingSlash = strings.HasSuffix(raw, "/")
	isAbs := strings.HasPrefix(raw, "/")
	d, f := path.Split(strings.Trim(raw, "/"))
	if isAbs {
		d = "/" + d
	}
	return d, f, hasTrailingSlash
}

func getLocalBaseDir(remote string) string {
	if mem := getMemStorage(); mem != nil && remote != "" {
		if customRoot, ok := mem.GetValue(remote, "root"); ok && strings.TrimSpace(customRoot) != "" {
			return strings.TrimSpace(customRoot)
		}
	}
	if isAndroid() {
		for _, candidate := range []string{"/storage/emulated/0", "/sdcard"} {
			if _, err := os.Stat(candidate); err == nil {
				return candidate
			}
		}
		return "/storage/emulated/0"
	}
	if runtime.GOOS == "windows" {
		sysDrive := strings.TrimSpace(os.Getenv("SystemDrive"))
		if isWindowsDrivePath(sysDrive) {
			return sysDrive[:2] + `\`
		}
		return `C:\`
	}
	return "/"
}

func makeFsTarget(remote, p string) string {
	remote = strings.TrimSpace(remote)
	raw := strings.TrimSpace(p)

	if remote == "" {
		if raw == "" || raw == "." {
			return "."
		}
		return raw
	}

	cleanPath := sanitizeRelativePath(raw)

	if isLocalRemote(remote) {
		base := getLocalBaseDir(remote)
		// Normalize Windows drive-letter roots (e.g. "C:\" or "D:/")
		if isWindowsDrivePath(base) {
			normBase := strings.TrimRight(strings.ReplaceAll(base, `\`, "/"), "/")
			normRaw := strings.TrimRight(strings.ReplaceAll(raw, `\`, "/"), "/")
			if normRaw == "" || strings.EqualFold(normRaw, normBase) {
				return remote + ":" + normBase + "/"
			}
			relRaw := normRaw
			if len(normRaw) > len(normBase) &&
				strings.EqualFold(normRaw[:len(normBase)], normBase) &&
				normRaw[len(normBase)] == '/' {
				relRaw = normRaw[len(normBase)+1:]
			}
			winCleanPath := sanitizeRelativePath(relRaw)
			if winCleanPath == "" {
				return remote + ":" + normBase + "/"
			}
			return remote + ":" + normBase + "/" + winCleanPath
		}
		if cleanPath == "" {
			if base == "/" {
				return remote + ":/"
			}
			return remote + ":" + base
		}
		if base != "/" && strings.HasPrefix(raw, "/") {
			cleanedAbs := path.Clean(strings.ReplaceAll(raw, `\`, "/"))
			normBase := strings.TrimRight(strings.ReplaceAll(base, `\`, "/"), "/")
			hasExplicitRoot := false
			if mem := getMemStorage(); mem != nil && remote != "" {
				if customRoot, ok := mem.GetValue(remote, "root"); ok && strings.TrimSpace(customRoot) != "" {
					hasExplicitRoot = true
				}
			}
			if cleanedAbs == normBase ||
				strings.HasPrefix(cleanedAbs, normBase+"/") ||
				(!hasExplicitRoot && isAndroid() && (cleanedAbs == "/storage" || strings.HasPrefix(cleanedAbs, "/storage/"))) {
				return remote + ":" + cleanedAbs
			}
		}
		if base == "/" {
			return remote + ":/" + cleanPath
		}
		normBase := strings.TrimRight(strings.ReplaceAll(base, `\`, "/"), "/")
		joined := path.Clean(normBase + "/" + cleanPath)
		if joined != normBase && !strings.HasPrefix(joined, normBase+"/") {
			return remote + ":" + normBase
		}
		return remote + ":" + joined
	}

	if strings.HasSuffix(remote, ":") {
		return remote + cleanPath
	}

	if strings.Contains(remote, ":") {
		if cleanPath == "" {
			return remote
		}
		return strings.TrimSuffix(remote, "/") + "/" + cleanPath
	}

	if cleanPath == "" {
		return remote + ":"
	}
	return remote + ":" + cleanPath
}

// --- Pure Go Internal Implementations ---

var accountingStartOnce sync.Once

func InitRcloneInternal(configPath string) Response {
	accountingStartOnce.Do(func() {
		if strings.TrimSpace(os.Getenv("GOGC")) == "" {
			debug.SetGCPercent(50)
		}
		if runtime.GOOS == "android" && strings.TrimSpace(os.Getenv("GOMEMLIMIT")) == "" {
			// Soft 96 MiB heap ceiling on Android to curb OOM kills under LMK.
			debug.SetMemoryLimit(96 << 20)
		}
		accounting.Start(context.Background())
	})

	cfg := strings.TrimSpace(configPath)
	cache.Clear()
	clearOAuthClientCache()
	globalMediaStreams.stopAllSessions()
	cleanupStaleSharedStagingFiles()
	if cfg != "" {
		memStorageMu.Lock()
		config.SetConfigPath(cfg)
		configfile.Install()
		config.LoadedData()
		memStorageMu.Unlock()
		return ResponseSuccess(map[string]string{
			"config_path": config.GetConfigPath(),
			"mode":        "file",
		})
	}

	ensureMemStorageInstalled()

	return ResponseSuccess(map[string]string{
		"config_path": config.GetConfigPath(),
		"mode":        "memory",
	})
}

func LoadConfigInMemoryInternal(content string) Response {
	mem := ensureMemStorageInstalled()
	err := mem.LoadFromIni(content)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to parse INI config: %w", err))
	}
	cache.Clear()
	clearOAuthClientCache()
	globalMediaStreams.stopAllSessions()

	return ResponseSuccess(map[string]interface{}{
		"message": "Config loaded into memory successfully",
		"remotes": mem.GetSectionList(),
	})
}

func ExportConfigInMemoryInternal() Response {
	mem := getMemStorage()
	if mem == nil {
		return ResponseSuccess("")
	}
	iniStr, err := mem.Serialize()
	if err != nil {
		return ResponseError(fmt.Errorf("failed to serialize config: %w", err))
	}
	return ResponseSuccess(iniStr)
}

func SetRemoteConfigInternal(remoteName, remoteType, optionsJson string) Response {
	rName := strings.TrimSpace(remoteName)
	rType := strings.TrimSpace(remoteType)
	if !isValidRemoteName(rName) || rType == "" || hasControlNewline(rType) {
		return ResponseError(fmt.Errorf("invalid remoteName or remoteType"))
	}

	opts := make(map[string]string)
	oJson := strings.TrimSpace(optionsJson)
	if oJson != "" {
		var rawMap map[string]interface{}
		if err := json.Unmarshal([]byte(oJson), &rawMap); err != nil {
			return ResponseError(fmt.Errorf("invalid options JSON: %w", err))
		}
		for k, v := range rawMap {
			if k == "" || hasControlNewline(k) || strings.Contains(k, "=") {
				return ResponseError(fmt.Errorf("invalid option key %q", k))
			}
			valStr := fmt.Sprintf("%v", v)
			if hasControlNewline(valStr) {
				return ResponseError(fmt.Errorf("option value for %q cannot contain newlines", k))
			}
			opts[k] = valStr
		}
	}

	if regInfo, findErr := fs.Find(rType); findErr == nil && regInfo != nil {
		for _, opt := range regInfo.Options {
			if !opt.IsPassword {
				continue
			}
			if raw, ok := opts[opt.Name]; ok && raw != "" {
				if _, revErr := obscure.Reveal(raw); revErr != nil {
					obscured, obErr := obscure.Obscure(raw)
					if obErr != nil {
						return ResponseError(fmt.Errorf("failed to obscure %s: %w", opt.Name, obErr))
					}
					opts[opt.Name] = obscured
				}
			}
		}
	}

	mem := ensureMemStorageInstalled()

	opts["type"] = rType
	mem.ReplaceSection(rName, opts)
	cache.ClearConfig(rName)
	clearOAuthClientCache()
	globalMediaStreams.stopSessionsForRemote(rName)

	return ResponseSuccess(map[string]string{
		"message": "Remote configured successfully",
		"remote":  rName,
		"type":    rType,
	})
}

func DeleteRemoteInternal(remoteName string) Response {
	rName := strings.TrimSpace(remoteName)
	if rName == "" {
		return ResponseError(fmt.Errorf("remoteName cannot be empty"))
	}
	if mem := getMemStorage(); mem != nil {
		mem.DeleteSection(rName)
	}
	cache.ClearConfig(rName)
	clearOAuthClientCache()
	globalMediaStreams.stopSessionsForRemote(rName)
	return ResponseSuccess(map[string]string{
		"message": "Remote deleted from config",
		"remote":  rName,
	})
}

func ListRemotesInternal() Response {
	remotes := config.GetRemotes()
	mem := getMemStorage()
	list := make([]RemoteInfo, 0, len(remotes))
	for _, r := range remotes {
		remoteTarget := ""
		if mem != nil {
			if val, ok := mem.GetValue(r.Name, "remote"); ok {
				remoteTarget = val
			} else if strings.EqualFold(r.Type, "local") {
				if rootVal, ok := mem.GetValue(r.Name, "root"); ok {
					remoteTarget = rootVal
				}
			}
		}
		list = append(list, RemoteInfo{
			Name:           r.Name,
			Type:           r.Type,
			Description:    r.Description,
			Remote:         remoteTarget,
			SupportsShared: remoteSupportsSharedWithMe(mem, r.Name, r.Type),
			SupportsTrash:  remoteSupportsTrash(mem, r.Name, r.Type),
		})
	}
	return ResponseSuccess(list)
}

// AboutInfo describes storage usage (total, used, free in bytes).
type AboutInfo struct {
	Total int64 `json:"total"`
	Used  int64 `json:"used"`
	Free  int64 `json:"free"`
}

// resolveRemoteFsAndRelPath returns a cached root fs.Fs for named remotes (keeping
// Google Drive dircache, SFTP SSH sessions, and HTTP pools warm across clicks) along
// with the relative path inside that Fs. Falls back to fs.NewFs for raw local paths.
func resolveRemoteFsAndRelPath(ctx context.Context, remote, p string) (fs.Fs, string, string, error) {
	trimmedRemote := strings.TrimSpace(remote)
	raw := strings.TrimSpace(p)
	target := makeFsTarget(trimmedRemote, raw)

	if trimmedRemote == "" {
		f, err := fs.NewFs(ctx, target)
		return f, "", target, err
	}

	// If remote already embeds a subpath (e.g. "gdrive:folder"), fall back to NewFs
	if strings.Contains(trimmedRemote, ":") {
		f, err := fs.NewFs(ctx, target)
		return f, "", target, err
	}

	relPath := strings.Trim(strings.ReplaceAll(raw, `\`, "/"), "/")
	if isLocalRemote(trimmedRemote) {
		base := getLocalBaseDir(trimmedRemote)
		if base != "/" && raw != "" {
			normBase := strings.TrimRight(strings.ReplaceAll(base, `\`, "/"), "/")
			normRaw := strings.TrimRight(strings.ReplaceAll(raw, `\`, "/"), "/")
			if isWindowsDrivePath(base) {
				if strings.EqualFold(normRaw, normBase) {
					relPath = ""
				} else if len(normRaw) > len(normBase) &&
					strings.EqualFold(normRaw[:len(normBase)], normBase) &&
					normRaw[len(normBase)] == '/' {
					relPath = strings.Trim(normRaw[len(normBase)+1:], "/")
				} else if isWindowsDrivePath(normRaw) {
					// Absolute path on a different Windows drive than the local remote's base root
					f, err := fs.NewFs(ctx, target)
					return f, "", target, err
				}
			} else if normRaw == normBase {
				relPath = ""
			} else if strings.HasPrefix(normRaw, normBase+"/") {
				relPath = strings.Trim(strings.TrimPrefix(normRaw, normBase+"/"), "/")
			} else if strings.HasPrefix(normRaw, "/") {
				// Absolute path outside the local remote's base root
				f, err := fs.NewFs(ctx, target)
				return f, "", target, err
			}
		}
	}

	rootTarget := makeFsTarget(trimmedRemote, "")
	fRoot, err := cache.Get(ctx, rootTarget)
	if err != nil {
		return nil, "", target, err
	}
	return fRoot, relPath, target, nil
}

func GetRemoteAboutInternal(remote string) Response {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	f, _, target, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
	}

	info := AboutInfo{
		Total: -1,
		Used:  -1,
		Free:  -1,
	}

	doAbout := f.Features().About
	if doAbout != nil {
		u, err := doAbout(ctx)
		if err == nil && u != nil {
			if u.Total != nil {
				info.Total = *u.Total
			}
			if u.Used != nil {
				info.Used = *u.Used
			}
			if u.Free != nil {
				info.Free = *u.Free
			} else if u.Total != nil && u.Used != nil {
				info.Free = *u.Total - *u.Used
			}
			if info.Used == -1 && u.Total != nil && u.Free != nil {
				info.Used = *u.Total - *u.Free
			}
		}
	}

	return ResponseSuccess(info)
}

func makeLocalBrowseTarget(remote, dirPath string) string {
	trimmedRemote := strings.TrimSpace(remote)
	raw := strings.TrimSpace(dirPath)
	if trimmedRemote == "" {
		if raw == "" || raw == "." {
			return ":local,copy_links=true:."
		}
		return ":local,copy_links=true:" + raw
	}
	target := makeFsTarget(trimmedRemote, raw)
	prefix := trimmedRemote + ":"
	if strings.HasPrefix(target, prefix) {
		return ":local,copy_links=true:" + strings.TrimPrefix(target, prefix)
	}
	return ":local,copy_links=true:" + raw
}

func ListDirectoryInternal(remote, dirPath string) Response {
	trimmedRemote := strings.TrimSpace(remote)
	if trimmedRemote != "" && containsDotDotSegment(dirPath) {
		return ResponseError(fmt.Errorf("invalid path %q: path traversal is not allowed", dirPath))
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	var (
		f       fs.Fs
		listDir string
		target  string
		err     error
	)
	if trimmedRemote == "" || (isLocalRemote(trimmedRemote) && !strings.Contains(trimmedRemote, ":")) {
		// Scope symlink dereferencing strictly to non-recursive local directory browsing
		// so system symlinks (e.g. /bin -> /usr/bin) stay navigable while recursive sync/search
		// never dereferences arbitrary symlinks.
		target = makeLocalBrowseTarget(trimmedRemote, dirPath)
		f, err = fs.NewFs(ctx, target)
		listDir = ""
	} else {
		f, listDir, target, err = resolveRemoteFsAndRelPath(ctx, trimmedRemote, dirPath)
	}
	if err != nil {
		return ResponseError(fmt.Errorf("failed to access remote %q: %w", target, err))
	}

	items := make([]FileItem, 0)
	opt := &operations.ListJSONOpt{
		Recurse:    false,
		NoMimeType: false,
	}

	cleanDir := strings.Trim(strings.ReplaceAll(dirPath, `\`, "/"), "/")

	err = operations.ListJSON(ctx, f, listDir, opt, func(item *operations.ListJSONItem) error {
		if item.Name == managedTrashDir {
			return nil
		}
		modTime := ""
		if !item.ModTime.When.IsZero() {
			modTime = item.ModTime.When.Format("2006-01-02T15:04:05Z07:00")
		}
		itemPath := item.Path
		if cleanDir != "" && !strings.HasPrefix(itemPath, cleanDir+"/") && itemPath != cleanDir {
			itemPath = cleanDir + "/" + item.Path
		}
		items = append(items, FileItem{
			Name:     item.Name,
			Path:     itemPath,
			IsDir:    item.IsDir,
			Size:     item.Size,
			ModTime:  modTime,
			MimeType: item.MimeType,
			ID:       item.ID,
		})
		return nil
	})

	if err != nil {
		return ResponseError(fmt.Errorf("failed to list directory %q: %w", target, err))
	}

	return ResponseSuccess(items)
}

func CopyFileInternal(srcRemote, srcPath, dstRemote, dstPath string) Response {
	if strings.TrimSpace(srcRemote) != "" && containsDotDotSegment(srcPath) {
		return ResponseError(fmt.Errorf("invalid srcPath %q: path traversal is not allowed", srcPath))
	}
	if strings.TrimSpace(dstRemote) != "" && containsDotDotSegment(dstPath) {
		return ResponseError(fmt.Errorf("invalid dstPath %q: path traversal is not allowed", dstPath))
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()

	trimmedSrc := strings.TrimSpace(srcPath)
	srcDir, srcFileName, _ := splitRemoteOrLocalPath(srcRemote, trimmedSrc)
	if srcFileName == "" {
		return ResponseError(fmt.Errorf("invalid srcPath: must specify a file name"))
	}

	trimmedDst := strings.TrimSpace(dstPath)
	var dstDir, dstFileName string
	isLocalDstDir := false
	if dstRemote == "" && trimmedDst != "" {
		if fi, err := os.Stat(trimmedDst); err == nil && fi.IsDir() {
			isLocalDstDir = true
		}
	}

	dstSplitDir, dstSplitFile, dstHasTrailingSlash := splitRemoteOrLocalPath(dstRemote, trimmedDst)
	if isLocalDstDir || dstHasTrailingSlash {
		if dstRemote == "" && (strings.Contains(trimmedDst, `\`) || isWindowsDrivePath(trimmedDst)) {
			dstDir = strings.TrimRight(strings.ReplaceAll(trimmedDst, `\`, "/"), "/")
			if isWindowsDrivePath(dstDir) && len(dstDir) == 2 {
				dstDir += "/"
			}
		} else {
			isAbsDst := strings.HasPrefix(trimmedDst, "/")
			isUncDst := strings.HasPrefix(trimmedDst, "//")
			dstDir = strings.Trim(trimmedDst, "/")
			if isUncDst {
				dstDir = "//" + dstDir
			} else if isAbsDst && !strings.HasPrefix(dstDir, "/") {
				dstDir = "/" + dstDir
			}
		}
		dstFileName = srcFileName
	} else {
		dstDir = dstSplitDir
		dstFileName = dstSplitFile
		if dstFileName == "" {
			dstFileName = srcFileName
		}
	}

	srcTarget := makeFsTarget(srcRemote, srcDir)
	dstTarget := makeFsTarget(dstRemote, dstDir)

	var (
		fsrc fs.Fs
		fdst fs.Fs
		err  error
	)
	if srcRemote != "" && !strings.Contains(srcRemote, ":") {
		fsrc, _, srcTarget, err = resolveRemoteFsAndRelPath(ctx, srcRemote, srcDir)
	} else {
		fsrc, err = fs.NewFs(ctx, srcTarget)
	}
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open source %q: %w", srcTarget, err))
	}

	if dstRemote != "" && !strings.Contains(dstRemote, ":") {
		fdst, _, dstTarget, err = resolveRemoteFsAndRelPath(ctx, dstRemote, dstDir)
	} else {
		fdst, err = fs.NewFs(ctx, dstTarget)
	}
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open destination %q: %w", dstTarget, err))
	}

	srcCopyName := srcFileName
	dstCopyName := dstFileName
	if srcRemote != "" && !strings.Contains(srcRemote, ":") {
		_, srcRel, _, rErr := resolveRemoteFsAndRelPath(ctx, srcRemote, trimmedSrc)
		if rErr == nil && srcRel != "" {
			srcCopyName = srcRel
		}
	}
	if dstRemote != "" && !strings.Contains(dstRemote, ":") {
		_, dstRel, _, rErr := resolveRemoteFsAndRelPath(ctx, dstRemote, path.Join(dstDir, dstFileName))
		if rErr == nil && dstRel != "" {
			dstCopyName = dstRel
		}
	}

	err = operations.CopyFile(ctx, fdst, fsrc, dstCopyName, srcCopyName)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to copy file: %w", err))
	}

	return ResponseSuccess(map[string]string{
		"message": "File copied successfully",
		"src":     srcTarget + "/" + srcFileName,
		"dst":     dstTarget + "/" + dstFileName,
	})
}

func MoveItemInternal(remote, srcPath, dstPath string, isDir bool) Response {
	trimmedRemote := strings.TrimSpace(remote)
	trimmedSrc := strings.TrimSpace(srcPath)
	trimmedDst := strings.TrimSpace(dstPath)

	if trimmedSrc == "" || trimmedDst == "" {
		return ResponseError(fmt.Errorf("srcPath and dstPath must not be empty"))
	}
	if !isDir && isDriveRemote(trimmedRemote) {
		trimmedDst = preserveDriveLinkExtension(trimmedSrc, trimmedDst)
	}
	if trimmedRemote != "" && (containsDotDotSegment(trimmedSrc) || containsDotDotSegment(trimmedDst)) {
		return ResponseError(fmt.Errorf("invalid path: path traversal is not allowed"))
	}

	normSrc := sanitizeRelativePath(trimmedSrc)
	normDst := sanitizeRelativePath(trimmedDst)
	if trimmedRemote == "" {
		normSrc = filepath.Clean(trimmedSrc)
		normDst = filepath.Clean(trimmedDst)
	}
	if normSrc == "" || normDst == "" {
		return ResponseError(fmt.Errorf("srcPath and dstPath must specify valid item paths"))
	}
	if normSrc == normDst {
		return ResponseSuccess(map[string]string{
			"message": "Source and destination are identical",
			"src":     trimmedSrc,
			"dst":     trimmedDst,
		})
	}
	if isDir {
		srcPrefix := strings.TrimRight(normSrc, "/\\")
		isSelfOrChild := false
		if runtime.GOOS == "windows" {
			lowSrc := strings.ToLower(srcPrefix)
			lowDst := strings.ToLower(normDst)
			isSelfOrChild = strings.HasPrefix(lowDst, lowSrc+"/") || strings.HasPrefix(lowDst, lowSrc+`\`)
		} else {
			isSelfOrChild = strings.HasPrefix(normDst, srcPrefix+"/") || strings.HasPrefix(normDst, srcPrefix+string(filepath.Separator))
		}
		if isSelfOrChild {
			return ResponseError(fmt.Errorf("cannot move directory into itself"))
		}
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	if isDir {
		srcTarget := makeFsTarget(trimmedRemote, trimmedSrc)
		dstTarget := makeFsTarget(trimmedRemote, trimmedDst)
		fsrc, err := fs.NewFs(ctx, srcTarget)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open source directory %q: %w", srcTarget, err))
		}
		fdst, err := fs.NewFs(ctx, dstTarget)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open destination directory %q: %w", dstTarget, err))
		}
		if err := rclonesync.MoveDir(ctx, fdst, fsrc, true, true); err != nil {
			return ResponseError(fmt.Errorf("failed to move directory: %w", err))
		}
		return ResponseSuccess(map[string]string{
			"message": "Directory moved successfully",
			"src":     srcTarget,
			"dst":     dstTarget,
		})
	}

	if trimmedRemote != "" && !strings.Contains(trimmedRemote, ":") {
		fRoot, srcRel, srcTarget, err := resolveRemoteFsAndRelPath(ctx, trimmedRemote, trimmedSrc)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open source %q: %w", srcTarget, err))
		}
		_, dstRel, dstTarget, err := resolveRemoteFsAndRelPath(ctx, trimmedRemote, trimmedDst)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open destination %q: %w", dstTarget, err))
		}
		if srcRel != "" && dstRel != "" {
			if err := operations.MoveFile(ctx, fRoot, fRoot, dstRel, srcRel); err != nil {
				return ResponseError(fmt.Errorf("failed to move file: %w", err))
			}
			return ResponseSuccess(map[string]string{
				"message": "File moved successfully",
				"src":     srcTarget,
				"dst":     dstTarget,
			})
		}
	}

	srcDir, srcFileName, _ := splitRemoteOrLocalPath(trimmedRemote, trimmedSrc)
	dstDir, dstFileName, _ := splitRemoteOrLocalPath(trimmedRemote, trimmedDst)
	if srcFileName == "" || dstFileName == "" {
		return ResponseError(fmt.Errorf("srcPath and dstPath must specify valid file names"))
	}

	srcTarget := makeFsTarget(trimmedRemote, srcDir)
	dstTarget := makeFsTarget(trimmedRemote, dstDir)
	fsrc, err := fs.NewFs(ctx, srcTarget)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open source %q: %w", srcTarget, err))
	}
	fdst, err := fs.NewFs(ctx, dstTarget)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open destination %q: %w", dstTarget, err))
	}
	if err := operations.MoveFile(ctx, fdst, fsrc, dstFileName, srcFileName); err != nil {
		return ResponseError(fmt.Errorf("failed to move file: %w", err))
	}
	return ResponseSuccess(map[string]string{
		"message": "File moved successfully",
		"src":     srcTarget + "/" + srcFileName,
		"dst":     dstTarget + "/" + dstFileName,
	})
}

func resolveLocalTargetAbsPath(trimmedRemote, trimmedPath string) string {
	if trimmedRemote == "" {
		return trimmedPath
	}
	if !isLocalRemote(trimmedRemote) || strings.Contains(trimmedRemote, ":") {
		return ""
	}
	target := makeFsTarget(trimmedRemote, trimmedPath)
	prefix := trimmedRemote + ":"
	if strings.HasPrefix(target, prefix) {
		return strings.TrimPrefix(target, prefix)
	}
	return ""
}

func deleteFsEntry(ctx context.Context, f fs.Fs, relPath, localAbsPath string) Response {
	// For local targets, check Lstat BEFORE invoking rclone so deleting a symlink
	// removes ONLY the symlink itself (never following into target files/directories).
	if localAbsPath != "" {
		if fi, lErr := os.Lstat(localAbsPath); lErr == nil && fi.Mode()&os.ModeSymlink != 0 {
			if rmErr := os.Remove(localAbsPath); rmErr != nil {
				return ResponseError(fmt.Errorf("failed to remove symlink %q: %w", relPath, rmErr))
			}
			return ResponseSuccess(map[string]string{
				"message": "File deleted successfully",
			})
		}
	}

	obj, err := f.NewObject(ctx, relPath)
	if err != nil {
		if errors.Is(err, fs.ErrorIsDir) {
			if pErr := operations.Purge(ctx, f, relPath); pErr != nil {
				return ResponseError(fmt.Errorf("failed to purge directory %q: %w", relPath, pErr))
			}
			return ResponseSuccess(map[string]string{
				"message": "Directory deleted successfully",
			})
		}
		if errors.Is(err, fs.ErrorObjectNotFound) || errors.Is(err, fs.ErrorNotAFile) {
			// Backends like Crypt (EncryptFileName != EncryptDirName) and S3
			// (virtual prefixes) return ErrorObjectNotFound for directories
			// instead of ErrorIsDir. Probe List() and purge if it is a directory.
			if _, listErr := f.List(ctx, relPath); listErr == nil {
				if pErr := operations.Purge(ctx, f, relPath); pErr != nil {
					return ResponseError(fmt.Errorf("failed to purge directory %q: %w", relPath, pErr))
				}
				return ResponseSuccess(map[string]string{
					"message": "Directory deleted successfully",
				})
			}
		}
		return ResponseError(fmt.Errorf("file not found %q: %w", relPath, err))
	}

	if err := operations.DeleteFile(ctx, obj); err != nil {
		return ResponseError(fmt.Errorf("failed to delete file %q: %w", relPath, err))
	}
	return ResponseSuccess(map[string]string{
		"message": "File deleted successfully",
	})
}

func DeleteFileInternal(remote, filePath string) Response {
	trimmed := strings.TrimSpace(filePath)
	trimmedRemote := strings.TrimSpace(remote)
	if trimmedRemote != "" && containsDotDotSegment(trimmed) {
		return ResponseError(fmt.Errorf("invalid path %q: path traversal is not allowed", filePath))
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	localAbsPath := resolveLocalTargetAbsPath(trimmedRemote, trimmed)
	if localAbsPath != "" && !filepath.IsAbs(localAbsPath) {
		if abs, absErr := filepath.Abs(localAbsPath); absErr == nil {
			localAbsPath = abs
		}
	}

	if localAbsPath != "" && isLinuxLocalTrashSupported() && !isInsideLinuxTrashDir(localAbsPath) {
		if trashErr := moveLocalPathToOSTrash(localAbsPath); trashErr == nil {
			return ResponseSuccess(map[string]string{
				"message": "Item moved to Trash",
			})
		}
	}

	var capturedOneDrive *TrashItem
	if isOneDriveRemote(trimmedRemote) && !strings.Contains(trimmedRemote, ":") {
		capturedOneDrive = captureOneDriveItemBeforeDelete(ctx, getMemStorage(), trimmedRemote, trimmed)
	}

	if trimmedRemote != "" && !strings.Contains(trimmedRemote, ":") {
		mem := getMemStorage()
		remoteType := ""
		if mem != nil {
			remoteType, _ = mem.GetValue(trimmedRemote, "type")
		}
		fRoot, relPath, target, err := resolveRemoteFsAndRelPath(ctx, trimmedRemote, trimmed)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
		}
		if relPath != "" {
			if shouldUseManagedTrash(mem, trimmedRemote, remoteType) && !isManagedTrashPath(relPath) {
				return moveToManagedTrash(ctx, fRoot, trimmedRemote, relPath)
			}
			resp := deleteFsEntry(ctx, fRoot, relPath, localAbsPath)
			if resp.Success && capturedOneDrive != nil {
				recordOneDriveDeletedItem(getMemStorage(), trimmedRemote, *capturedOneDrive)
			}
			return resp
		}
	}

	dir, fileName, _ := splitRemoteOrLocalPath(trimmedRemote, trimmed)
	target := makeFsTarget(remote, dir)

	f, err := fs.NewFs(ctx, target)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
	}

	resp := deleteFsEntry(ctx, f, fileName, localAbsPath)
	if resp.Success && capturedOneDrive != nil {
		recordOneDriveDeletedItem(getMemStorage(), trimmedRemote, *capturedOneDrive)
	}
	return resp
}

func MakeDirInternal(remote, dirPath string) Response {
	trimmed := strings.TrimSpace(dirPath)
	trimmedRemote := strings.TrimSpace(remote)
	if trimmedRemote != "" && containsDotDotSegment(trimmed) {
		return ResponseError(fmt.Errorf("invalid path %q: path traversal is not allowed", dirPath))
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	if trimmedRemote != "" && !strings.Contains(trimmedRemote, ":") {
		fRoot, relPath, target, err := resolveRemoteFsAndRelPath(ctx, trimmedRemote, trimmed)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
		}
		if relPath != "" {
			if err := operations.Mkdir(ctx, fRoot, relPath); err != nil {
				return ResponseError(fmt.Errorf("failed to create directory %q: %w", dirPath, err))
			}
			return ResponseSuccess(map[string]string{
				"message": "Directory created successfully",
				"dir":     dirPath,
			})
		}
	}

	parentDir, newDir, _ := splitRemoteOrLocalPath(trimmedRemote, trimmed)
	target := makeFsTarget(remote, parentDir)

	f, err := fs.NewFs(ctx, target)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
	}

	err = operations.Mkdir(ctx, f, newDir)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to create directory %q: %w", newDir, err))
	}

	return ResponseSuccess(map[string]string{
		"message": "Directory created successfully",
		"dir":     dirPath,
	})
}

// CreatePublicLinkInternal generates or removes a public shareable link for a file or directory.
func CreatePublicLinkInternal(remote, filePath string, unlink bool) Response {
	trimmedRemote := strings.TrimSpace(remote)
	trimmedPath := strings.TrimSpace(filePath)

	if trimmedRemote == "" {
		return ResponseError(fmt.Errorf("remote is required for creating a public link"))
	}
	if containsDotDotSegment(trimmedPath) {
		return ResponseError(fmt.Errorf("invalid path %q: path traversal is not allowed", filePath))
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	cleanPath := sanitizeRelativePath(trimmedPath)
	f, _, target, err := resolveRemoteFsAndRelPath(ctx, trimmedRemote, "")
	if err != nil {
		return ResponseError(fmt.Errorf("failed to open remote %q: %w", target, err))
	}

	link, err := operations.PublicLink(ctx, f, cleanPath, fs.DurationOff, unlink)
	if err != nil {
		return ResponseError(fmt.Errorf("failed to create public link: %w", err))
	}

	return ResponseSuccess(map[string]string{
		"link": link,
	})
}

// TransferJob represents an active or past file transfer operation.
type TransferJob struct {
	ID               string             `json:"id"`
	SrcRemote        string             `json:"src_remote"`
	SrcPath          string             `json:"src_path"`
	DstRemote        string             `json:"dst_remote"`
	DstPath          string             `json:"dst_path"`
	IsMove           bool               `json:"is_move"`
	Status           string             `json:"status"` // "queued", "running", "completed", "failed", "cancelled"
	Bytes            int64              `json:"bytes"`
	TotalBytes       int64              `json:"total_bytes"`
	FilesTransferred int64              `json:"files_transferred,omitempty"`
	TotalFiles       int64              `json:"total_files,omitempty"`
	Checks           int64              `json:"checks,omitempty"`
	Errors           int64              `json:"errors,omitempty"`
	Percentage       int                `json:"percentage"`
	Speed            float64            `json:"speed"` // bytes/sec
	ETA              int64              `json:"eta"`   // seconds
	Error            string             `json:"error,omitempty"`
	StartTime        string             `json:"start_time"`
	EndTime          string             `json:"end_time,omitempty"`
	cancel           context.CancelFunc `json:"-"`
}

// TransferManager keeps track of all initiated transfers thread-safely.
type TransferManager struct {
	mu      sync.RWMutex
	jobs    map[string]*TransferJob
	jobList []string
	counter int64
}

var globalTransferManager = &TransferManager{
	jobs: make(map[string]*TransferJob),
}

func cloneTransferJob(j *TransferJob) *TransferJob {
	if j == nil {
		return nil
	}
	copyJob := *j
	copyJob.cancel = nil
	return &copyJob
}

func StartTransferInternal(srcRemote, srcPath, dstRemote, dstPath string, isMove bool) Response {
	if strings.TrimSpace(srcRemote) != "" && containsDotDotSegment(srcPath) {
		return ResponseError(fmt.Errorf("invalid srcPath %q: path traversal is not allowed", srcPath))
	}
	if strings.TrimSpace(dstRemote) != "" && containsDotDotSegment(dstPath) {
		return ResponseError(fmt.Errorf("invalid dstPath %q: path traversal is not allowed", dstPath))
	}

	_, srcFileName, _ := splitRemoteOrLocalPath(srcRemote, srcPath)
	if srcFileName == "" {
		return ResponseError(fmt.Errorf("invalid srcPath: must specify a file name"))
	}

	jobID := fmt.Sprintf("job_%d_%d", time.Now().UnixMilli(), atomic.AddInt64(&globalTransferManager.counter, 1))
	ctx, cancel := context.WithCancel(context.Background())

	job := &TransferJob{
		ID:        jobID,
		SrcRemote: srcRemote,
		SrcPath:   srcPath,
		DstRemote: dstRemote,
		DstPath:   dstPath,
		IsMove:    isMove,
		Status:    "queued",
		StartTime: time.Now().Format(time.RFC3339),
		cancel:    cancel,
	}

	globalTransferManager.mu.Lock()
	globalTransferManager.jobs[jobID] = job
	globalTransferManager.jobList = append(globalTransferManager.jobList, jobID)
	prunedIDs := pruneTerminalJobsLocked()
	snapshot := cloneTransferJob(job)
	globalTransferManager.mu.Unlock()
	for _, pid := range prunedIDs {
		deleteStatsGroup(pid)
	}

	go func() {
		defer cancel()
		defer deleteStatsGroup(jobID)
		defer func() {
			if r := recover(); r != nil {
				globalTransferManager.mu.Lock()
				job.Status = "failed"
				job.Error = fmt.Sprintf("panic: %v", r)
				job.EndTime = time.Now().Format(time.RFC3339)
				job.cancel = nil
				globalTransferManager.mu.Unlock()
			}
		}()

		globalTransferManager.mu.Lock()
		if ctx.Err() != nil || job.Status == "cancelled" {
			if job.Status != "cancelled" {
				job.Status = "cancelled"
				job.Error = "Transfer cancelled by user"
				job.EndTime = time.Now().Format(time.RFC3339)
			}
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			return
		}
		job.Status = "running"
		globalTransferManager.mu.Unlock()

		srcDir, sFileName, _ := splitRemoteOrLocalPath(srcRemote, srcPath)

		var dDir, dFileName string
		trimmedDst := strings.TrimSpace(dstPath)

		isLocalDstDir := false
		if dstRemote == "" && trimmedDst != "" {
			if fi, err := os.Stat(dstPath); err == nil && fi.IsDir() {
				isLocalDstDir = true
			}
		}

		dstSplitDir, dstSplitFile, dstHasTrailingSlash := splitRemoteOrLocalPath(dstRemote, trimmedDst)
		if trimmedDst == "" {
			dDir = ""
			dFileName = sFileName
		} else if isLocalDstDir || dstHasTrailingSlash {
			if dstRemote == "" && (strings.Contains(trimmedDst, `\`) || isWindowsDrivePath(trimmedDst)) {
				dDir = strings.TrimRight(strings.ReplaceAll(trimmedDst, `\`, "/"), "/")
				if isWindowsDrivePath(dDir) && len(dDir) == 2 {
					dDir += "/"
				}
			} else {
				isAbsDst := strings.HasPrefix(trimmedDst, "/")
				isUncDst := strings.HasPrefix(trimmedDst, "//")
				dDir = strings.Trim(trimmedDst, "/")
				if isUncDst {
					dDir = "//" + dDir
				} else if isAbsDst && !strings.HasPrefix(dDir, "/") {
					dDir = "/" + dDir
				}
			}
			dFileName = sFileName
		} else {
			dDir = dstSplitDir
			dFileName = dstSplitFile
			if dFileName == "" {
				dFileName = sFileName
			}
		}

		srcTarget := makeFsTarget(srcRemote, srcDir)
		dstTarget := makeFsTarget(dstRemote, dDir)

		jobCtx := accounting.WithStatsGroup(ctx, jobID)
		stats := accounting.StatsGroup(jobCtx, jobID)

		fsrc, err := fs.NewFs(jobCtx, srcTarget)
		if err != nil {
			globalTransferManager.mu.Lock()
			job.Status = "failed"
			job.Error = fmt.Sprintf("failed to open source %q: %v", srcTarget, err)
			job.EndTime = time.Now().Format(time.RFC3339)
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			stats.ResetCounters()
			return
		}

		fdst, err := fs.NewFs(jobCtx, dstTarget)
		if err != nil {
			globalTransferManager.mu.Lock()
			job.Status = "failed"
			job.Error = fmt.Sprintf("failed to open destination %q: %v", dstTarget, err)
			job.EndTime = time.Now().Format(time.RFC3339)
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			stats.ResetCounters()
			return
		}

		srcObj, err := fsrc.NewObject(jobCtx, sFileName)
		if err == nil && srcObj != nil {
			globalTransferManager.mu.Lock()
			job.TotalBytes = srcObj.Size()
			globalTransferManager.mu.Unlock()
		}

		var opErr error
		if isMove {
			opErr = operations.MoveFile(jobCtx, fdst, fsrc, dFileName, sFileName)
		} else {
			opErr = operations.CopyFile(jobCtx, fdst, fsrc, dFileName, sFileName)
		}

		globalTransferManager.mu.Lock()
		applyStatsToJobLocked(job, stats)
		job.EndTime = time.Now().Format(time.RFC3339)
		job.cancel = nil

		if opErr != nil {
			if jobCtx.Err() == context.Canceled || job.Status == "cancelled" {
				job.Status = "cancelled"
				job.Error = "Transfer cancelled by user"
			} else {
				job.Status = "failed"
				job.Error = opErr.Error()
			}
		} else if job.Status != "cancelled" {
			job.Status = "completed"
			if job.TotalBytes > 0 {
				job.Bytes = job.TotalBytes
			}
			job.Percentage = 100
		}
		globalTransferManager.mu.Unlock()
		stats.ResetCounters()
	}()

	return ResponseSuccess(snapshot)
}

const maxTerminalSyncJobs = 50
const maxTerminalTransferJobs = 100

func applyStatsToJobLocked(j *TransferJob, stats *accounting.StatsInfo) {
	if j == nil || stats == nil {
		return
	}
	rcStats, err := stats.RemoteStats(true)
	if err != nil || rcStats == nil {
		return
	}
	if b, ok := rcStats["bytes"].(int64); ok && b > j.Bytes {
		j.Bytes = b
	}
	if tb, ok := rcStats["totalBytes"].(int64); ok && tb > 0 {
		j.TotalBytes = tb
	}
	if sp, ok := rcStats["speed"].(float64); ok {
		j.Speed = sp
	}
	if ft, ok := rcStats["transfers"].(int64); ok && ft >= 0 {
		j.FilesTransferred = ft
	}
	if tf, ok := rcStats["totalTransfers"].(int64); ok && tf >= 0 {
		j.TotalFiles = tf
	}
	if ch, ok := rcStats["checks"].(int64); ok && ch >= 0 {
		j.Checks = ch
	}
	if errs, ok := rcStats["errors"].(int64); ok && errs >= 0 {
		j.Errors = errs
	}
	switch eta := rcStats["eta"].(type) {
	case float64:
		if !math.IsNaN(eta) && !math.IsInf(eta, 0) && eta >= 0 {
			j.ETA = int64(math.Round(eta))
		}
	case int64:
		if eta >= 0 {
			j.ETA = eta
		}
	}
	if j.TotalBytes > 0 {
		j.Percentage = int((j.Bytes * 100) / j.TotalBytes)
		if j.Percentage > 100 {
			j.Percentage = 100
		}
	}
}

func pruneTerminalJobsLocked() []string {
	terminalSyncIDs := make([]string, 0)
	terminalRegularIDs := make([]string, 0)
	for _, id := range globalTransferManager.jobList {
		j, ok := globalTransferManager.jobs[id]
		if !ok || j.Status == "running" || j.Status == "queued" {
			continue
		}
		if strings.HasPrefix(id, "sync_") {
			terminalSyncIDs = append(terminalSyncIDs, id)
		} else {
			terminalRegularIDs = append(terminalRegularIDs, id)
		}
	}

	syncExcess := len(terminalSyncIDs) - maxTerminalSyncJobs
	regularExcess := len(terminalRegularIDs) - maxTerminalTransferJobs
	if syncExcess <= 0 && regularExcess <= 0 {
		return nil
	}

	toDrop := make(map[string]struct{})
	droppedIDs := make([]string, 0)
	if syncExcess > 0 {
		for i := 0; i < syncExcess; i++ {
			id := terminalSyncIDs[i]
			toDrop[id] = struct{}{}
			droppedIDs = append(droppedIDs, id)
			delete(globalTransferManager.jobs, id)
		}
	}
	if regularExcess > 0 {
		for i := 0; i < regularExcess; i++ {
			id := terminalRegularIDs[i]
			toDrop[id] = struct{}{}
			droppedIDs = append(droppedIDs, id)
			delete(globalTransferManager.jobs, id)
		}
	}

	remaining := make([]string, 0, len(globalTransferManager.jobList)-len(toDrop))
	for _, id := range globalTransferManager.jobList {
		if _, drop := toDrop[id]; !drop {
			remaining = append(remaining, id)
		}
	}
	globalTransferManager.jobList = remaining
	return droppedIDs
}

func ensurePrivateDir(candidate string, checkOwner bool) (string, error) {
	if err := os.MkdirAll(candidate, 0o700); err != nil {
		return "", err
	}
	lfi, err := os.Lstat(candidate)
	if err != nil {
		return "", err
	}
	if !lfi.IsDir() {
		return "", fmt.Errorf("private directory %q is not a regular directory", candidate)
	}
	dirFile, err := os.Open(candidate)
	if err != nil {
		return "", err
	}
	defer dirFile.Close()
	fi, err := dirFile.Stat()
	if err != nil {
		return "", err
	}
	if !fi.IsDir() || !os.SameFile(lfi, fi) {
		return "", fmt.Errorf("private directory %q changed during verification", candidate)
	}
	if checkOwner && !isDirOwnedByCurrentUser(fi) {
		return "", fmt.Errorf("private directory %q is not owned by current user", candidate)
	}
	if runtime.GOOS != "windows" && fi.Mode().Perm() != 0o700 {
		if err := dirFile.Chmod(0o700); err != nil {
			return "", err
		}
	}
	return candidate, nil
}

func resolveBisyncWorkdir(requested string) string {
	dir := strings.TrimSpace(requested)
	if dir != "" {
		if safe, err := ensurePrivateDir(dir, false); err == nil {
			return safe
		}
	}
	if cacheDir, err := os.UserCacheDir(); err == nil && strings.TrimSpace(cacheDir) != "" {
		candidate := filepath.Join(cacheDir, "dev.leonardobani.unifycloud", "bisync")
		if safe, err := ensurePrivateDir(candidate, false); err == nil {
			return safe
		}
	}
	if rclonebisync.DefaultWorkdir != "" {
		if safe, err := ensurePrivateDir(rclonebisync.DefaultWorkdir, false); err == nil {
			return safe
		}
	}
	if tmpFallback, err := os.MkdirTemp("", "unifycloud-bisync-*"); err == nil {
		return tmpFallback
	}
	fallback := filepath.Join(os.TempDir(), fmt.Sprintf("unifycloud_bisync_%s", currentUserSuffix()))
	if safe, err := ensurePrivateDir(fallback, true); err == nil {
		return safe
	}
	return fallback
}

func StartSyncInternal(srcRemote, srcPath, dstRemote, dstPath, syncMode string) Response {
	trimmedSrcRemote := strings.TrimSpace(srcRemote)
	trimmedDstRemote := strings.TrimSpace(dstRemote)
	trimmedSrc := strings.TrimSpace(srcPath)
	trimmedDst := strings.TrimSpace(dstPath)

	if trimmedSrcRemote != "" && containsDotDotSegment(trimmedSrc) {
		return ResponseError(fmt.Errorf("invalid srcPath %q: path traversal is not allowed", srcPath))
	}
	if trimmedDstRemote != "" && containsDotDotSegment(trimmedDst) {
		return ResponseError(fmt.Errorf("invalid dstPath %q: path traversal is not allowed", dstPath))
	}

	if trimmedSrcRemote == "" {
		if trimmedSrc == "" {
			return ResponseError(fmt.Errorf("invalid srcPath: must specify a source directory"))
		}
		fi, err := os.Stat(trimmedSrc)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open source directory %q: %w", trimmedSrc, err))
		}
		if !fi.IsDir() {
			return ResponseError(fmt.Errorf("source path %q is not a directory", trimmedSrc))
		}
	}

	if trimmedDstRemote == "" {
		if trimmedDst == "" {
			return ResponseError(fmt.Errorf("invalid dstPath: must specify a local destination directory"))
		}
		if fi, err := os.Stat(trimmedDst); err == nil {
			if !fi.IsDir() {
				return ResponseError(fmt.Errorf("destination path %q is not a directory", trimmedDst))
			}
		} else if os.IsNotExist(err) {
			if mkErr := os.MkdirAll(trimmedDst, 0o750); mkErr != nil {
				return ResponseError(fmt.Errorf("failed to create destination directory %q: %w", trimmedDst, mkErr))
			}
		} else {
			return ResponseError(fmt.Errorf("failed to open destination directory %q: %w", trimmedDst, err))
		}
	}

	jobID := fmt.Sprintf("sync_%d_%d", time.Now().UnixMilli(), atomic.AddInt64(&globalTransferManager.counter, 1))
	ctx, cancel := context.WithCancel(context.Background())

	rawMode := strings.TrimSpace(syncMode)
	modePart := rawMode
	bisyncWorkdirReq := ""
	if idx := strings.Index(rawMode, "|"); idx != -1 {
		modePart = rawMode[:idx]
		bisyncWorkdirReq = strings.TrimSpace(rawMode[idx+1:])
	}
	normalizedMode := strings.ToLower(strings.TrimSpace(modePart))
	if normalizedMode != "copy" && normalizedMode != "sync" && normalizedMode != "bisync" {
		normalizedMode = "sync"
	}

	job := &TransferJob{
		ID:        jobID,
		SrcRemote: trimmedSrcRemote,
		SrcPath:   trimmedSrc,
		DstRemote: trimmedDstRemote,
		DstPath:   trimmedDst,
		IsMove:    false,
		Status:    "queued",
		StartTime: time.Now().Format(time.RFC3339),
		cancel:    cancel,
	}

	globalTransferManager.mu.Lock()
	globalTransferManager.jobs[jobID] = job
	globalTransferManager.jobList = append(globalTransferManager.jobList, jobID)
	prunedIDs := pruneTerminalJobsLocked()
	snapshot := cloneTransferJob(job)
	globalTransferManager.mu.Unlock()
	for _, pid := range prunedIDs {
		deleteStatsGroup(pid)
	}

	go func() {
		defer cancel()
		defer deleteStatsGroup(jobID)
		defer func() {
			if r := recover(); r != nil {
				globalTransferManager.mu.Lock()
				job.Status = "failed"
				job.Error = fmt.Sprintf("panic: %v", r)
				job.EndTime = time.Now().Format(time.RFC3339)
				job.cancel = nil
				globalTransferManager.mu.Unlock()
			}
		}()

		globalTransferManager.mu.Lock()
		if ctx.Err() != nil || job.Status == "cancelled" {
			if job.Status != "cancelled" {
				job.Status = "cancelled"
				job.Error = "Sync cancelled by user"
				job.EndTime = time.Now().Format(time.RFC3339)
			}
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			return
		}
		job.Status = "running"
		globalTransferManager.mu.Unlock()

		srcTarget := makeFsTarget(trimmedSrcRemote, trimmedSrc)
		dstTarget := makeFsTarget(trimmedDstRemote, trimmedDst)

		jobCtx := accounting.WithStatsGroup(ctx, jobID)
		stats := accounting.StatsGroup(jobCtx, jobID)

		fsrc, err := fs.NewFs(jobCtx, srcTarget)
		if err != nil {
			globalTransferManager.mu.Lock()
			if jobCtx.Err() == context.Canceled || job.Status == "cancelled" {
				job.Status = "cancelled"
				job.Error = "Sync cancelled by user"
			} else {
				job.Status = "failed"
				job.Error = fmt.Sprintf("failed to open source directory %q: %v", srcTarget, err)
			}
			job.EndTime = time.Now().Format(time.RFC3339)
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			stats.ResetCounters()
			return
		}

		fdst, err := fs.NewFs(jobCtx, dstTarget)
		if err != nil {
			globalTransferManager.mu.Lock()
			if jobCtx.Err() == context.Canceled || job.Status == "cancelled" {
				job.Status = "cancelled"
				job.Error = "Sync cancelled by user"
			} else {
				job.Status = "failed"
				job.Error = fmt.Sprintf("failed to open destination directory %q: %v", dstTarget, err)
			}
			job.EndTime = time.Now().Format(time.RFC3339)
			job.cancel = nil
			globalTransferManager.mu.Unlock()
			stats.ResetCounters()
			return
		}

		maxRetries := fs.GetConfig(jobCtx).Retries
		if maxRetries <= 0 {
			maxRetries = 3
		}

		var opErr error
		for try := 1; try <= maxRetries; try++ {
			if jobCtx.Err() != nil {
				opErr = jobCtx.Err()
				break
			}

			switch normalizedMode {
			case "copy":
				opErr = rclonesync.CopyDir(jobCtx, fdst, fsrc, false)
			case "bisync":
				workDir := resolveBisyncWorkdir(bisyncWorkdirReq)
				basePath := bilib.BasePath(jobCtx, workDir, fsrc, fdst)
				listing1 := basePath + ".path1.lst"
				listing2 := basePath + ".path2.lst"
				hasPrior := bilib.FileExists(listing1) && bilib.FileExists(listing2)
				hasBackup := bilib.FileExists(listing1+"-old") && bilib.FileExists(listing2+"-old")
				needsResync := !hasPrior && !hasBackup

				if needsResync {
					// Ensure remote/destination directory exists before first-run resync
					_ = fdst.Mkdir(jobCtx, "")
				}

				bisyncOpt := &rclonebisync.Options{
					Workdir:         workDir,
					Resync:          needsResync,
					ResyncMode:      rclonebisync.PreferNone,
					ConflictResolve: rclonebisync.PreferNewer,
					ConflictLoser:   rclonebisync.ConflictLoserNumber,
					Resilient:       true,
					Recover:         true,
					MaxLock:         fs.Duration(15 * time.Minute),
					MaxDelete:       100,
					CheckSync:       rclonebisync.CheckSyncTrue,
					CompareFlag:     "size,modtime",
				}
				if needsResync {
					bisyncOpt.ResyncMode = rclonebisync.PreferNewer
				}
				opErr = rclonebisync.Bisync(jobCtx, fsrc, fdst, bisyncOpt)
			default:
				opErr = rclonesync.Sync(jobCtx, fdst, fsrc, false)
			}

			if opErr != nil {
				opErr = fs.CountError(jobCtx, opErr)
			}
			if opErr == nil && stats.Errored() {
				if lastErr := stats.GetLastError(); lastErr != nil {
					opErr = lastErr
				} else {
					opErr = fmt.Errorf("sync completed with %d error(s)", stats.GetErrors())
				}
			}

			if opErr == nil || jobCtx.Err() != nil {
				break
			}
			if stats.HadFatalError() || (!stats.HadRetryError() && fserrors.IsNoRetryError(opErr)) {
				break
			}

			if try < maxRetries {
				backoff := time.Duration(try*2) * time.Second
				if retryAfter := stats.RetryAfter(); !retryAfter.IsZero() {
					if d := time.Until(retryAfter); d > 0 {
						if d > 60*time.Second {
							d = 60 * time.Second
						}
						backoff = d
					}
				}
				timer := time.NewTimer(backoff)
				select {
				case <-timer.C:
				case <-jobCtx.Done():
					timer.Stop()
				}
				if jobCtx.Err() != nil {
					opErr = jobCtx.Err()
					break
				}
				stats.ResetErrors()
			}
		}

		globalTransferManager.mu.Lock()
		applyStatsToJobLocked(job, stats)
		job.EndTime = time.Now().Format(time.RFC3339)
		job.cancel = nil

		if opErr != nil {
			if jobCtx.Err() == context.Canceled || job.Status == "cancelled" {
				job.Status = "cancelled"
				job.Error = "Sync cancelled by user"
			} else {
				job.Status = "failed"
				job.Error = opErr.Error()
			}
		} else if job.Status != "cancelled" {
			job.Status = "completed"
			if job.TotalBytes > 0 {
				job.Bytes = job.TotalBytes
			}
			job.Percentage = 100
		}
		globalTransferManager.mu.Unlock()
		stats.ResetCounters()
	}()

	return ResponseSuccess(snapshot)
}

func GetTransferProgressInternal(jobId string) Response {
	targetID := strings.TrimSpace(jobId)

	if targetID != "" {
		globalTransferManager.mu.RLock()
		job, ok := globalTransferManager.jobs[targetID]
		isRunning := ok && job.Status == "running"
		var snap *TransferJob
		if ok && !isRunning {
			snap = cloneTransferJob(job)
		}
		globalTransferManager.mu.RUnlock()
		if !ok {
			return ResponseError(fmt.Errorf("job %q not found", targetID))
		}
		if !isRunning {
			return ResponseSuccess(snap)
		}
		stats := accounting.StatsGroup(context.Background(), targetID)
		globalTransferManager.mu.Lock()
		job, ok = globalTransferManager.jobs[targetID]
		if !ok {
			globalTransferManager.mu.Unlock()
			return ResponseError(fmt.Errorf("job %q not found", targetID))
		}
		if job.Status == "running" {
			applyStatsToJobLocked(job, stats)
		}
		snap = cloneTransferJob(job)
		globalTransferManager.mu.Unlock()
		return ResponseSuccess(snap)
	}

	globalTransferManager.mu.RLock()
	ids := make([]string, len(globalTransferManager.jobList))
	copy(ids, globalTransferManager.jobList)
	runningIDs := make([]string, 0, 8)
	for _, id := range ids {
		if j, ok := globalTransferManager.jobs[id]; ok && j.Status == "running" {
			runningIDs = append(runningIDs, id)
		}
	}
	globalTransferManager.mu.RUnlock()

	if len(runningIDs) > 0 {
		statsByID := make(map[string]*accounting.StatsInfo, len(runningIDs))
		for _, id := range runningIDs {
			statsByID[id] = accounting.StatsGroup(context.Background(), id)
		}
		globalTransferManager.mu.Lock()
		list := make([]*TransferJob, 0, len(ids))
		for _, id := range ids {
			if j, ok := globalTransferManager.jobs[id]; ok {
				if j.Status == "running" {
					if st, exists := statsByID[id]; exists {
						applyStatsToJobLocked(j, st)
					}
				}
				list = append(list, cloneTransferJob(j))
			}
		}
		globalTransferManager.mu.Unlock()
		return ResponseSuccess(list)
	}

	globalTransferManager.mu.RLock()
	list := make([]*TransferJob, 0, len(ids))
	for _, id := range ids {
		if j, ok := globalTransferManager.jobs[id]; ok {
			list = append(list, cloneTransferJob(j))
		}
	}
	globalTransferManager.mu.RUnlock()
	return ResponseSuccess(list)
}

func CancelTransferInternal(jobId string) Response {
	id := strings.TrimSpace(jobId)
	if id == "" {
		return ResponseError(fmt.Errorf("jobId must not be empty"))
	}

	globalTransferManager.mu.Lock()
	defer globalTransferManager.mu.Unlock()

	job, ok := globalTransferManager.jobs[id]
	if !ok {
		return ResponseError(fmt.Errorf("job %q not found", id))
	}

	if job.Status == "running" || job.Status == "queued" {
		if job.cancel != nil {
			job.cancel()
		}
		job.Status = "cancelled"
		job.Error = "Transfer cancelled by user"
		job.EndTime = time.Now().Format(time.RFC3339)
	}

	return ResponseSuccess(map[string]interface{}{
		"id":      id,
		"status":  job.Status,
		"message": "Transfer cancelled successfully",
	})
}

func ClearCompletedTransfersInternal() Response {
	globalTransferManager.mu.Lock()

	remainingList := make([]string, 0)
	clearedIDs := make([]string, 0)
	activeCount := 0
	for _, id := range globalTransferManager.jobList {
		job, ok := globalTransferManager.jobs[id]
		if !ok {
			continue
		}
		if job.Status == "running" || job.Status == "queued" {
			remainingList = append(remainingList, id)
			activeCount++
		} else if strings.HasPrefix(id, "sync_") {
			// Preserve sync_* jobs so SyncNotifier._monitorJob never loses terminal state
			// when the user taps "Clear Completed" in the regular Transfers sheet.
			remainingList = append(remainingList, id)
		} else {
			delete(globalTransferManager.jobs, id)
			clearedIDs = append(clearedIDs, id)
		}
	}
	globalTransferManager.jobList = remainingList
	globalTransferManager.mu.Unlock()

	for _, id := range clearedIDs {
		deleteStatsGroup(id)
	}

	return ResponseSuccess(map[string]interface{}{
		"message":      "Completed transfers cleared",
		"active_count": activeCount,
	})
}

// --- Global Cross-Cloud Search ---

const defaultMaxSearchResults = 500
const maxTerminalSearchJobs = 20

var errMaxResultsReached = errors.New("max search results reached")

// SearchRequest defines parameters for an asynchronous cross-cloud search job.
type SearchRequest struct {
	Remotes        []string `json:"remotes"`
	BasePath       string   `json:"base_path"`
	Query          string   `json:"query"`
	Extensions     []string `json:"extensions"`
	MinSize        int64    `json:"min_size"`
	MaxSize        int64    `json:"max_size"`
	ModifiedAfter  string   `json:"modified_after"`
	ModifiedBefore string   `json:"modified_before"`
	MaxDepth       int      `json:"max_depth"`
	IncludeDirs    bool     `json:"include_dirs"`
	MaxResults     int      `json:"max_results"`
}

// SearchStartResponse is returned immediately by StartSearch.
type SearchStartResponse struct {
	JobID  string `json:"job_id"`
	Status string `json:"status"`
}

// SearchJobSnapshot represents the status, counters, and matched results of a search job.
type SearchJobSnapshot struct {
	JobID         string     `json:"job_id"`
	Status        string     `json:"status"`
	ScannedFiles  int64      `json:"scanned_files"`
	ScannedDirs   int64      `json:"scanned_dirs"`
	CurrentRemote string     `json:"current_remote"`
	ActiveRemotes []string   `json:"active_remotes,omitempty"`
	Truncated     bool       `json:"truncated"`
	TotalResults  int        `json:"total_results"`
	Offset        int        `json:"offset"`
	Results       []FileItem `json:"results"`
	Warnings      []string   `json:"warnings"`
	Error         string     `json:"error,omitempty"`
}

type searchJob struct {
	mu            sync.RWMutex
	jobID         string
	status        string
	scannedFiles  int64
	scannedDirs   int64
	currentRemote string
	activeRemotes map[string]struct{}
	truncated     bool
	userCancelled bool
	results       []FileItem
	warnings      []string
	errMsg        string
	cancel        context.CancelFunc
}

func (j *searchJob) snapshotSince(offset int) SearchJobSnapshot {
	j.mu.RLock()
	defer j.mu.RUnlock()

	total := len(j.results)
	if offset < 0 {
		offset = 0
	}
	if offset > total {
		offset = total
	}
	delta := j.results[offset:]
	resultsCopy := make([]FileItem, len(delta))
	copy(resultsCopy, delta)
	warningsCopy := make([]string, len(j.warnings))
	copy(warningsCopy, j.warnings)
	activeCopy := make([]string, 0, len(j.activeRemotes))
	for r := range j.activeRemotes {
		activeCopy = append(activeCopy, r)
	}
	sort.Strings(activeCopy)

	return SearchJobSnapshot{
		JobID:         j.jobID,
		Status:        j.status,
		ScannedFiles:  atomic.LoadInt64(&j.scannedFiles),
		ScannedDirs:   atomic.LoadInt64(&j.scannedDirs),
		CurrentRemote: j.currentRemote,
		ActiveRemotes: activeCopy,
		Truncated:     j.truncated,
		TotalResults:  total,
		Offset:        offset,
		Results:       resultsCopy,
		Warnings:      warningsCopy,
		Error:         j.errMsg,
	}
}

func (j *searchJob) snapshot() SearchJobSnapshot {
	return j.snapshotSince(0)
}

type searchManager struct {
	mu       sync.RWMutex
	jobs     map[string]*searchJob
	jobOrder []string
	counter  int64
}

var globalSearchManager = &searchManager{
	jobs: make(map[string]*searchJob),
}

func pruneTerminalSearchJobsLocked() {
	terminalIDs := make([]string, 0)
	for _, id := range globalSearchManager.jobOrder {
		job, ok := globalSearchManager.jobs[id]
		if !ok {
			continue
		}
		job.mu.RLock()
		isRunning := job.status == "running"
		job.mu.RUnlock()
		if !isRunning {
			terminalIDs = append(terminalIDs, id)
		}
	}
	excess := len(terminalIDs) - maxTerminalSearchJobs
	if excess <= 0 {
		return
	}
	toDrop := make(map[string]struct{}, excess)
	for i := 0; i < excess; i++ {
		id := terminalIDs[i]
		toDrop[id] = struct{}{}
		delete(globalSearchManager.jobs, id)
	}
	remaining := make([]string, 0, len(globalSearchManager.jobOrder)-excess)
	for _, id := range globalSearchManager.jobOrder {
		if _, drop := toDrop[id]; !drop {
			if _, exists := globalSearchManager.jobs[id]; exists {
				remaining = append(remaining, id)
			}
		}
	}
	globalSearchManager.jobOrder = remaining
}

type compiledSearchFilter struct {
	queryLower    string
	isGlob        bool
	matchFullPath bool
	extSet        map[string]struct{}
	minSize       int64
	maxSize       int64
	hasModAfter   bool
	modAfter      time.Time
	hasModBefore  bool
	modBefore     time.Time
	maxDepth      int
	includeDirs   bool
	maxResults    int
}

func compileSearchFilter(req SearchRequest) (*compiledSearchFilter, error) {
	queryLower := strings.ToLower(strings.TrimSpace(req.Query))
	isGlob := strings.ContainsAny(queryLower, "*?[")
	matchFullPath := strings.Contains(queryLower, "/")

	extSet := make(map[string]struct{})
	for _, rawExt := range req.Extensions {
		e := strings.ToLower(strings.TrimSpace(rawExt))
		if e == "" {
			continue
		}
		if !strings.HasPrefix(e, ".") {
			e = "." + e
		}
		extSet[e] = struct{}{}
	}

	var modAfter, modBefore time.Time
	hasModAfter := false
	hasModBefore := false
	if rawAfter := strings.TrimSpace(req.ModifiedAfter); rawAfter != "" {
		t, err := time.Parse(time.RFC3339Nano, rawAfter)
		if err != nil {
			t, err = time.Parse(time.RFC3339, rawAfter)
			if err != nil {
				return nil, fmt.Errorf("invalid modified_after timestamp %q: %w", rawAfter, err)
			}
		}
		modAfter = t
		hasModAfter = true
	}
	if rawBefore := strings.TrimSpace(req.ModifiedBefore); rawBefore != "" {
		t, err := time.Parse(time.RFC3339Nano, rawBefore)
		if err != nil {
			t, err = time.Parse(time.RFC3339, rawBefore)
			if err != nil {
				return nil, fmt.Errorf("invalid modified_before timestamp %q: %w", rawBefore, err)
			}
		}
		modBefore = t
		hasModBefore = true
	}

	maxResults := req.MaxResults
	if maxResults <= 0 {
		maxResults = defaultMaxSearchResults
	}

	return &compiledSearchFilter{
		queryLower:    queryLower,
		isGlob:        isGlob,
		matchFullPath: matchFullPath,
		extSet:        extSet,
		minSize:       req.MinSize,
		maxSize:       req.MaxSize,
		hasModAfter:   hasModAfter,
		modAfter:      modAfter,
		hasModBefore:  hasModBefore,
		modBefore:     modBefore,
		maxDepth:      req.MaxDepth,
		includeDirs:   req.IncludeDirs,
		maxResults:    maxResults,
	}, nil
}

func (f *compiledSearchFilter) matches(item *operations.ListJSONItem, fullPath, rawRelPath string) bool {
	return f.matchesMeta(item.Name, item.IsDir, item.Size, item.ModTime.When, fullPath, rawRelPath)
}

func (f *compiledSearchFilter) matchesMeta(name string, isDir bool, size int64, modTime time.Time, fullPath, rawRelPath string) bool {
	if f.maxDepth > 0 {
		trimmed := strings.Trim(rawRelPath, "/")
		if strings.Count(trimmed, "/") > f.maxDepth {
			return false
		}
	}

	if isDir && !f.includeDirs {
		return false
	}

	if len(f.extSet) > 0 {
		if isDir {
			return false
		}
		ext := strings.ToLower(path.Ext(name))
		if _, ok := f.extSet[ext]; !ok {
			return false
		}
	}

	if f.minSize > 0 {
		if isDir || size < f.minSize {
			return false
		}
	} else if f.minSize == 0 {
		if !isDir && size < 0 {
			return false
		}
	}

	if f.maxSize > 0 {
		if isDir || size < 0 || size > f.maxSize {
			return false
		}
	}

	if f.hasModAfter || f.hasModBefore {
		if modTime.IsZero() {
			return false
		}
		if f.hasModAfter && modTime.Before(f.modAfter) {
			return false
		}
		if f.hasModBefore && modTime.After(f.modBefore) {
			return false
		}
	}

	if f.queryLower != "" {
		if f.matchFullPath {
			pathLower := strings.ToLower(fullPath)
			if f.isGlob {
				matchedPath, errP := path.Match(f.queryLower, pathLower)
				if errP != nil {
					if !strings.Contains(pathLower, f.queryLower) {
						return false
					}
				} else if !matchedPath {
					return false
				}
			} else if !strings.Contains(pathLower, f.queryLower) {
				return false
			}
		} else {
			nameLower := strings.ToLower(name)
			if f.isGlob {
				matchedName, errN := path.Match(f.queryLower, nameLower)
				if errN != nil {
					if !strings.Contains(nameLower, f.queryLower) {
						return false
					}
				} else if !matchedName {
					return false
				}
			} else if !strings.Contains(nameLower, f.queryLower) {
				return false
			}
		}
	}

	return true
}

func resolveSearchTargets(req SearchRequest) ([]string, string) {
	rawBase := strings.TrimSpace(req.BasePath)
	if len(req.Remotes) == 1 && strings.TrimSpace(req.Remotes[0]) == "" && rawBase != "" {
		return []string{""}, rawBase
	}

	if len(req.Remotes) > 0 {
		seen := make(map[string]struct{}, len(req.Remotes))
		targets := make([]string, 0, len(req.Remotes))
		for _, r := range req.Remotes {
			trimmed := strings.TrimSpace(r)
			if trimmed == "" {
				continue
			}
			if _, ok := seen[trimmed]; ok {
				continue
			}
			seen[trimmed] = struct{}{}
			targets = append(targets, trimmed)
		}
		if len(targets) == 1 && rawBase != "" {
			return targets, rawBase
		}
		return targets, ""
	}

	configured := config.GetRemotes()
	targets := make([]string, 0, len(configured))
	for _, r := range configured {
		targets = append(targets, r.Name)
	}
	return targets, ""
}

func StartSearchInternal(requestJson string) Response {
	req := SearchRequest{
		MinSize:    -1,
		MaxSize:    -1,
		MaxResults: defaultMaxSearchResults,
	}
	trimmedJson := strings.TrimSpace(requestJson)
	if trimmedJson != "" {
		if err := json.Unmarshal([]byte(trimmedJson), &req); err != nil {
			return ResponseError(fmt.Errorf("invalid search request JSON: %w", err))
		}
	}

	filter, err := compileSearchFilter(req)
	if err != nil {
		return ResponseError(err)
	}

	targets, effectiveBase := resolveSearchTargets(req)
	jobID := fmt.Sprintf("search_%d_%d", time.Now().UnixMilli(), atomic.AddInt64(&globalSearchManager.counter, 1))
	ctx, cancel := context.WithCancel(context.Background())

	job := &searchJob{
		jobID:         jobID,
		status:        "running",
		activeRemotes: make(map[string]struct{}, len(targets)),
		results:       make([]FileItem, 0),
		warnings:      make([]string, 0),
		cancel:        cancel,
	}

	globalSearchManager.mu.Lock()
	globalSearchManager.jobs[jobID] = job
	globalSearchManager.jobOrder = append(globalSearchManager.jobOrder, jobID)
	pruneTerminalSearchJobsLocked()
	globalSearchManager.mu.Unlock()

	go func() {
		defer func() {
			if r := recover(); r != nil {
				job.mu.Lock()
				job.status = "failed"
				job.errMsg = fmt.Sprintf("panic: %v", r)
				job.currentRemote = ""
				job.cancel = nil
				job.mu.Unlock()
			}
			cancel()
		}()

		if len(targets) == 0 {
			job.mu.Lock()
			if job.userCancelled {
				job.status = "cancelled"
			} else {
				job.status = "completed"
			}
			job.cancel = nil
			job.mu.Unlock()
			return
		}

		// Bound concurrent remote scans with a generous semaphore so typical
		// setups (2-8 drives) search 100% in parallel while large multi-drive
		// setups cannot exhaust file descriptors, memory, or API rate limits.
		const maxSearchRemoteConcurrency = 8
		sem := make(chan struct{}, maxSearchRemoteConcurrency)
		var wg sync.WaitGroup
		var failedCount int64

		for _, remoteName := range targets {
			if ctx.Err() != nil {
				break
			}
			select {
			case sem <- struct{}{}:
			case <-ctx.Done():
				break
			}
			if ctx.Err() != nil {
				<-sem
				break
			}
			wg.Add(1)
			go func(rName string) {
				defer func() {
					<-sem
					wg.Done()
				}()
				displayRemote := rName
				if displayRemote == "" {
					displayRemote = "local"
				}

				job.mu.Lock()
				job.activeRemotes[displayRemote] = struct{}{}
				job.currentRemote = displayRemote
				job.mu.Unlock()

				defer func() {
					if r := recover(); r != nil {
						atomic.AddInt64(&failedCount, 1)
						job.mu.Lock()
						job.warnings = append(job.warnings, fmt.Sprintf("%s: panic: %v", displayRemote, r))
						job.mu.Unlock()
					}
					job.mu.Lock()
					delete(job.activeRemotes, displayRemote)
					if job.currentRemote == displayRemote {
						job.currentRemote = ""
						for remaining := range job.activeRemotes {
							job.currentRemote = remaining
							break
						}
					}
					job.mu.Unlock()
				}()

				if ctx.Err() != nil {
					return
				}

				if isSharedRemoteKey(rName) {
					baseRemote := stripSharedRemotePrefix(rName)
					searchErr := searchSharedRemote(ctx, job, baseRemote, rName, filter, cancel)
					if searchErr != nil && !errors.Is(searchErr, errMaxResultsReached) && !errors.Is(searchErr, context.Canceled) && ctx.Err() == nil {
						atomic.AddInt64(&failedCount, 1)
						job.mu.Lock()
						job.warnings = append(job.warnings, fmt.Sprintf("%s: %v", rName, searchErr))
						job.mu.Unlock()
					}
					return
				}

				f, listDir, _, err := resolveRemoteFsAndRelPath(ctx, rName, effectiveBase)
				if err != nil {
					if ctx.Err() == nil && !errors.Is(err, context.Canceled) {
						atomic.AddInt64(&failedCount, 1)
						displayRemote := rName
						if displayRemote == "" {
							displayRemote = "local"
						}
						job.mu.Lock()
						job.warnings = append(job.warnings, fmt.Sprintf("%s: %v", displayRemote, err))
						job.mu.Unlock()
					}
					return
				}

				cleanBase := strings.Trim(effectiveBase, "/")
				cleanListDir := strings.Trim(listDir, "/")
				opt := &operations.ListJSONOpt{
					Recurse:    true,
					NoMimeType: false,
				}

				listErr := operations.ListJSON(ctx, f, listDir, opt, func(item *operations.ListJSONItem) error {
					if ctx.Err() != nil {
						return ctx.Err()
					}
					if item.IsDir {
						atomic.AddInt64(&job.scannedDirs, 1)
					} else {
						atomic.AddInt64(&job.scannedFiles, 1)
					}

					relForDepth := item.Path
					if cleanListDir != "" && strings.HasPrefix(relForDepth, cleanListDir+"/") {
						relForDepth = strings.TrimPrefix(relForDepth, cleanListDir+"/")
					}

					fullPath := item.Path
					if rName == "" && (strings.HasPrefix(effectiveBase, "/") || isWindowsDrivePath(effectiveBase)) {
						normBase := strings.TrimRight(strings.ReplaceAll(effectiveBase, `\`, "/"), "/")
						normFull := strings.ReplaceAll(fullPath, `\`, "/")
						if normBase != "" && !strings.HasPrefix(normFull, normBase+"/") && !strings.EqualFold(normFull, normBase) {
							fullPath = normBase + "/" + strings.TrimLeft(normFull, "/")
						} else {
							fullPath = normFull
						}
					} else if cleanBase != "" && !strings.HasPrefix(fullPath, cleanBase+"/") && fullPath != cleanBase {
						fullPath = cleanBase + "/" + fullPath
					}

					if !filter.matches(item, fullPath, relForDepth) {
						return nil
					}

					modTime := ""
					if !item.ModTime.When.IsZero() {
						modTime = item.ModTime.When.Format("2006-01-02T15:04:05Z07:00")
					}

					job.mu.Lock()
					if len(job.results) >= filter.maxResults {
						job.truncated = true
						job.mu.Unlock()
						cancel()
						return errMaxResultsReached
					}
					job.results = append(job.results, FileItem{
						Name:     item.Name,
						Path:     fullPath,
						IsDir:    item.IsDir,
						Size:     item.Size,
						ModTime:  modTime,
						MimeType: item.MimeType,
						ID:       item.ID,
						Remote:   rName,
					})
					job.mu.Unlock()
					return nil
				})

				if listErr != nil && !errors.Is(listErr, errMaxResultsReached) && !errors.Is(listErr, context.Canceled) && ctx.Err() == nil {
					atomic.AddInt64(&failedCount, 1)
					displayRemote := rName
					if displayRemote == "" {
						displayRemote = "local"
					}
					job.mu.Lock()
					job.warnings = append(job.warnings, fmt.Sprintf("%s: %v", displayRemote, listErr))
					job.mu.Unlock()
				}
			}(remoteName)
		}

		wg.Wait()

		job.mu.Lock()
		defer job.mu.Unlock()
		job.currentRemote = ""
		job.activeRemotes = make(map[string]struct{})
		job.cancel = nil
		if job.userCancelled {
			job.status = "cancelled"
			if job.errMsg == "" {
				job.errMsg = "Search cancelled by user"
			}
		} else if !job.truncated && int(failedCount) >= len(targets) {
			job.status = "failed"
			job.errMsg = strings.Join(job.warnings, "; ")
		} else {
			job.status = "completed"
		}
	}()

	return ResponseSuccess(SearchStartResponse{
		JobID:  jobID,
		Status: "running",
	})
}

func GetSearchStatusSinceInternal(jobId string, offset int) Response {
	id := strings.TrimSpace(jobId)
	if id == "" {
		return ResponseError(fmt.Errorf("jobId must not be empty"))
	}

	globalSearchManager.mu.RLock()
	job, ok := globalSearchManager.jobs[id]
	globalSearchManager.mu.RUnlock()
	if !ok {
		return ResponseError(fmt.Errorf("search job %q not found", id))
	}

	return ResponseSuccess(job.snapshotSince(offset))
}

func GetSearchStatusInternal(jobId string) Response {
	return GetSearchStatusSinceInternal(jobId, 0)
}

func CancelSearchInternal(jobId string) Response {
	id := strings.TrimSpace(jobId)
	if id == "" {
		return ResponseError(fmt.Errorf("jobId must not be empty"))
	}

	globalSearchManager.mu.RLock()
	job, ok := globalSearchManager.jobs[id]
	globalSearchManager.mu.RUnlock()
	if !ok {
		return ResponseError(fmt.Errorf("search job %q not found", id))
	}

	job.mu.Lock()
	if job.status == "running" {
		job.userCancelled = true
		job.status = "cancelled"
		job.errMsg = "Search cancelled by user"
		job.currentRemote = ""
		if job.cancel != nil {
			job.cancel()
		}
	}
	status := job.status
	job.mu.Unlock()

	return ResponseSuccess(map[string]interface{}{
		"job_id":  id,
		"status":  status,
		"message": "Search cancelled successfully",
	})
}

func ClearSearchInternal(jobId string) Response {
	id := strings.TrimSpace(jobId)
	if id == "" {
		return ResponseError(fmt.Errorf("jobId must not be empty"))
	}

	globalSearchManager.mu.Lock()
	defer globalSearchManager.mu.Unlock()

	job, ok := globalSearchManager.jobs[id]
	if !ok {
		return ResponseError(fmt.Errorf("search job %q not found", id))
	}

	job.mu.RLock()
	isRunning := job.status == "running"
	job.mu.RUnlock()
	if isRunning {
		return ResponseError(fmt.Errorf("cannot clear running search job %q", id))
	}

	delete(globalSearchManager.jobs, id)
	for i, existing := range globalSearchManager.jobOrder {
		if existing == id {
			globalSearchManager.jobOrder = append(globalSearchManager.jobOrder[:i], globalSearchManager.jobOrder[i+1:]...)
			break
		}
	}
	return ResponseSuccess(map[string]interface{}{
		"job_id":  id,
		"message": "Search job cleared",
	})
}

// --- Memory Trimming ---

func hasActiveWork() bool {
	globalTransferManager.mu.RLock()
	for _, job := range globalTransferManager.jobs {
		if job != nil && (job.Status == "running" || job.Status == "queued") {
			globalTransferManager.mu.RUnlock()
			return true
		}
	}
	globalTransferManager.mu.RUnlock()

	globalSearchManager.mu.RLock()
	for _, job := range globalSearchManager.jobs {
		if job == nil {
			continue
		}
		job.mu.RLock()
		running := job.status == "running"
		job.mu.RUnlock()
		if running {
			globalSearchManager.mu.RUnlock()
			return true
		}
	}
	globalSearchManager.mu.RUnlock()
	return false
}

// TrimMemoryInternal flushes idle rclone/HTTP/auth caches and returns freed Go heap
// pages back to the OS. Active transfer/search caches are preserved when busy.
func TrimMemoryInternal(aggressive bool) Response {
	busy := hasActiveWork()
	cachesCleared := false
	if !busy {
		cache.Clear()
		if tr, ok := http.DefaultTransport.(*http.Transport); ok {
			tr.CloseIdleConnections()
		}
		if aggressive {
			clearOAuthClientCache()
			clearProviderClientCaches()
		}
		cachesCleared = true
	}
	runtime.GC()
	debug.FreeOSMemory()
	return ResponseSuccess(map[string]interface{}{
		"caches_cleared": cachesCleared,
		"aggressive":     aggressive,
		"busy":           busy,
	})
}

// --- CGO Exported Interface ---

//export TrimMemory
func TrimMemory(aggressive C.int) *C.char {
	return safeCResponse(func() Response {
		return TrimMemoryInternal(aggressive != 0)
	})
}

//export FreeString
func FreeString(str *C.char) {
	if str != nil {
		C.uc_free_cstr(str)
	}
}

//export InitRclone
func InitRclone(configPath *C.char) *C.char {
	cfg := ""
	if configPath != nil {
		cfg = C.GoString(configPath)
	}
	return safeCResponse(func() Response {
		return InitRcloneInternal(cfg)
	})
}

//export LoadConfigInMemory
func LoadConfigInMemory(configContent *C.char) *C.char {
	content := ""
	if configContent != nil {
		content = C.GoString(configContent)
	}
	return safeCResponse(func() Response {
		return LoadConfigInMemoryInternal(content)
	})
}

//export ExportConfigInMemory
func ExportConfigInMemory() *C.char {
	return safeCResponse(ExportConfigInMemoryInternal)
}

//export SetRemoteConfig
func SetRemoteConfig(remoteName *C.char, remoteType *C.char, optionsJson *C.char) *C.char {
	if remoteName == nil || remoteType == nil {
		return cResponse(ResponseError(fmt.Errorf("remoteName and remoteType cannot be null")))
	}
	rName := C.GoString(remoteName)
	rType := C.GoString(remoteType)
	oJson := ""
	if optionsJson != nil {
		oJson = C.GoString(optionsJson)
	}
	return safeCResponse(func() Response {
		return SetRemoteConfigInternal(rName, rType, oJson)
	})
}

//export DeleteRemote
func DeleteRemote(remoteName *C.char) *C.char {
	if remoteName == nil {
		return cResponse(ResponseError(fmt.Errorf("remoteName cannot be null")))
	}
	rName := C.GoString(remoteName)
	return safeCResponse(func() Response {
		return DeleteRemoteInternal(rName)
	})
}

// ListSupportedBackendsInternal returns metadata and visible configurator options
// for every rclone backend compiled into this binary.
func ListSupportedBackendsInternal() Response {
	backends := make([]BackendInfo, 0, len(fs.Registry))
	for _, reg := range fs.Registry {
		if reg == nil || reg.Name == "" || reg.Hide {
			continue
		}
		hasToken := false
		hasClientID := false
		opts := make([]BackendOptionInfo, 0, len(reg.Options))
		for _, opt := range reg.Options {
			if opt.Name == "token" {
				hasToken = true
			} else if opt.Name == "client_id" {
				hasClientID = true
			}
			if (opt.Hide & fs.OptionHideConfigurator) != 0 {
				continue
			}

			valType := "string"
			defaultVal := ""
			if opt.Default != nil {
				switch v := opt.Default.(type) {
				case bool:
					valType = "bool"
					if v {
						defaultVal = "true"
					} else {
						defaultVal = "false"
					}
				case int, int8, int16, int32, int64, uint, uint8, uint16, uint32, uint64, fs.SizeSuffix:
					valType = "int"
					defaultVal = fmt.Sprintf("%v", v)
				case string:
					defaultVal = v
				default:
					s := fmt.Sprintf("%v", v)
					if s != "" {
						defaultVal = s
					}
				}
			}

			examples := make([]BackendOptionExample, 0, len(opt.Examples))
			for _, ex := range opt.Examples {
				examples = append(examples, BackendOptionExample{
					Value:    ex.Value,
					Help:     strings.TrimSpace(ex.Help),
					Provider: ex.Provider,
				})
			}

			opts = append(opts, BackendOptionInfo{
				Name:         opt.Name,
				Help:         strings.TrimSpace(opt.Help),
				DefaultValue: defaultVal,
				Required:     opt.Required,
				IsPassword:   opt.IsPassword,
				Advanced:     opt.Advanced,
				Sensitive:    opt.Sensitive,
				Exclusive:    opt.Exclusive,
				Provider:     opt.Provider,
				ValueType:    valType,
				Examples:     examples,
			})
		}

		backends = append(backends, BackendInfo{
			Name:        reg.Name,
			Description: strings.TrimSpace(reg.Description),
			HasOAuth:    hasToken && hasClientID,
			Options:     opts,
		})
	}

	sort.Slice(backends, func(i, j int) bool {
		return backends[i].Name < backends[j].Name
	})

	return ResponseSuccess(backends)
}

//export ListRemotes
func ListRemotes() *C.char {
	return safeCResponse(ListRemotesInternal)
}

//export ListSupportedBackends
func ListSupportedBackends() *C.char {
	return safeCResponse(ListSupportedBackendsInternal)
}

//export GetRemoteAbout
func GetRemoteAbout(remote *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	return safeCResponse(func() Response {
		return GetRemoteAboutInternal(rem)
	})
}

//export ListDirectory
func ListDirectory(remote *C.char, dirPath *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	dp := ""
	if dirPath != nil {
		dp = C.GoString(dirPath)
	}
	return safeCResponse(func() Response {
		return ListDirectoryInternal(rem, dp)
	})
}

//export CopyFile
func CopyFile(srcRemote *C.char, srcPath *C.char, dstRemote *C.char, dstPath *C.char) *C.char {
	sRem := ""
	if srcRemote != nil {
		sRem = C.GoString(srcRemote)
	}
	sPath := ""
	if srcPath != nil {
		sPath = C.GoString(srcPath)
	}
	dRem := ""
	if dstRemote != nil {
		dRem = C.GoString(dstRemote)
	}
	dPath := ""
	if dstPath != nil {
		dPath = C.GoString(dstPath)
	}
	return safeCResponse(func() Response {
		return CopyFileInternal(sRem, sPath, dRem, dPath)
	})
}

//export MoveItem
func MoveItem(remote *C.char, srcPath *C.char, dstPath *C.char, isDir C.int) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	sPath := ""
	if srcPath != nil {
		sPath = C.GoString(srcPath)
	}
	dPath := ""
	if dstPath != nil {
		dPath = C.GoString(dstPath)
	}
	return safeCResponse(func() Response {
		return MoveItemInternal(rem, sPath, dPath, isDir != 0)
	})
}

//export DeleteFile
func DeleteFile(remote *C.char, filePath *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	fp := ""
	if filePath != nil {
		fp = C.GoString(filePath)
	}
	return safeCResponse(func() Response {
		return DeleteFileInternal(rem, fp)
	})
}

//export MakeDir
func MakeDir(remote *C.char, dirPath *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	dp := ""
	if dirPath != nil {
		dp = C.GoString(dirPath)
	}
	return safeCResponse(func() Response {
		return MakeDirInternal(rem, dp)
	})
}

//export StartTransfer
func StartTransfer(srcRemote *C.char, srcPath *C.char, dstRemote *C.char, dstPath *C.char, isMove C.int) *C.char {
	sRem := ""
	if srcRemote != nil {
		sRem = C.GoString(srcRemote)
	}
	sPath := ""
	if srcPath != nil {
		sPath = C.GoString(srcPath)
	}
	dRem := ""
	if dstRemote != nil {
		dRem = C.GoString(dstRemote)
	}
	dPath := ""
	if dstPath != nil {
		dPath = C.GoString(dstPath)
	}
	return safeCResponse(func() Response {
		return StartTransferInternal(sRem, sPath, dRem, dPath, isMove != 0)
	})
}

//export GetTransferProgress
func GetTransferProgress(jobId *C.char) *C.char {
	targetID := ""
	if jobId != nil {
		targetID = C.GoString(jobId)
	}
	return safeCResponse(func() Response {
		return GetTransferProgressInternal(targetID)
	})
}

//export CancelTransfer
func CancelTransfer(jobId *C.char) *C.char {
	if jobId == nil {
		return cResponse(ResponseError(fmt.Errorf("jobId must not be null")))
	}
	id := C.GoString(jobId)
	return safeCResponse(func() Response {
		return CancelTransferInternal(id)
	})
}

//export ClearCompletedTransfers
func ClearCompletedTransfers() *C.char {
	return safeCResponse(ClearCompletedTransfersInternal)
}

//export CreatePublicLink
func CreatePublicLink(remote *C.char, filePath *C.char, unlink C.int) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	fp := ""
	if filePath != nil {
		fp = C.GoString(filePath)
	}
	isUnlink := (unlink != 0)
	return safeCResponse(func() Response {
		return CreatePublicLinkInternal(rem, fp, isUnlink)
	})
}

//export StartSync
func StartSync(srcRemote *C.char, srcPath *C.char, dstRemote *C.char, dstPath *C.char, syncMode *C.char) *C.char {
	sRem := ""
	if srcRemote != nil {
		sRem = C.GoString(srcRemote)
	}
	sPath := ""
	if srcPath != nil {
		sPath = C.GoString(srcPath)
	}
	dRem := ""
	if dstRemote != nil {
		dRem = C.GoString(dstRemote)
	}
	dPath := ""
	if dstPath != nil {
		dPath = C.GoString(dstPath)
	}
	mode := "sync"
	if syncMode != nil {
		mode = C.GoString(syncMode)
	}
	return safeCResponse(func() Response {
		return StartSyncInternal(sRem, sPath, dRem, dPath, mode)
	})
}

//export StartSearch
func StartSearch(requestJson *C.char) *C.char {
	reqStr := ""
	if requestJson != nil {
		reqStr = C.GoString(requestJson)
	}
	return safeCResponse(func() Response {
		return StartSearchInternal(reqStr)
	})
}

//export GetSearchStatus
func GetSearchStatus(jobId *C.char) *C.char {
	id := ""
	if jobId != nil {
		id = C.GoString(jobId)
	}
	return safeCResponse(func() Response {
		return GetSearchStatusInternal(id)
	})
}

//export GetSearchStatusSince
func GetSearchStatusSince(jobId *C.char, offset C.int) *C.char {
	id := ""
	if jobId != nil {
		id = C.GoString(jobId)
	}
	return safeCResponse(func() Response {
		return GetSearchStatusSinceInternal(id, int(offset))
	})
}

//export CancelSearch
func CancelSearch(jobId *C.char) *C.char {
	if jobId == nil {
		return cResponse(ResponseError(fmt.Errorf("jobId must not be null")))
	}
	id := C.GoString(jobId)
	return safeCResponse(func() Response {
		return CancelSearchInternal(id)
	})
}

//export ClearSearch
func ClearSearch(jobId *C.char) *C.char {
	if jobId == nil {
		return cResponse(ResponseError(fmt.Errorf("jobId must not be null")))
	}
	id := C.GoString(jobId)
	return safeCResponse(func() Response {
		return ClearSearchInternal(id)
	})
}

//export GetThumbnail
func GetThumbnail(remote *C.char, filePath *C.char, fileID *C.char, maxSize C.int, allowRangeFallback C.int) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	fp := ""
	if filePath != nil {
		fp = C.GoString(filePath)
	}
	fid := ""
	if fileID != nil {
		fid = C.GoString(fileID)
	}
	return safeCResponse(func() Response {
		return GetThumbnailInternal(rem, fp, fid, int(maxSize), allowRangeFallback != 0)
	})
}

//export ListSharedWithMe
func ListSharedWithMe(remote *C.char, folderID *C.char, remoteDriveID *C.char, folderPath *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	fid := ""
	if folderID != nil {
		fid = C.GoString(folderID)
	}
	did := ""
	if remoteDriveID != nil {
		did = C.GoString(remoteDriveID)
	}
	fp := ""
	if folderPath != nil {
		fp = C.GoString(folderPath)
	}
	return safeCResponse(func() Response {
		return ListSharedWithMeInternal(rem, fid, did, fp)
	})
}

//export StartSharedTransfer
func StartSharedTransfer(requestJson *C.char) *C.char {
	reqStr := ""
	if requestJson != nil {
		reqStr = C.GoString(requestJson)
	}
	return safeCResponse(func() Response {
		return StartSharedTransferInternal(reqStr)
	})
}

//export GetWebOpenURL
func GetWebOpenURL(remote *C.char, filePath *C.char, fileID *C.char, remoteDriveID *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	fp := ""
	if filePath != nil {
		fp = C.GoString(filePath)
	}
	fid := ""
	if fileID != nil {
		fid = C.GoString(fileID)
	}
	did := ""
	if remoteDriveID != nil {
		did = C.GoString(remoteDriveID)
	}
	return safeCResponse(func() Response {
		return GetWebOpenURLInternal(rem, fp, fid, did)
	})
}

//export ResolveCloudLink
func ResolveCloudLink(rawUrl *C.char, preferredRemote *C.char) *C.char {
	u := ""
	if rawUrl != nil {
		u = C.GoString(rawUrl)
	}
	pref := ""
	if preferredRemote != nil {
		pref = C.GoString(preferredRemote)
	}
	return safeCResponse(func() Response {
		return ResolveCloudLinkInternal(u, pref)
	})
}

//export StartMediaStream
func StartMediaStream(requestJson *C.char) *C.char {
	reqStr := ""
	if requestJson != nil {
		reqStr = C.GoString(requestJson)
	}
	return safeCResponse(func() Response {
		return StartMediaStreamInternal(reqStr)
	})
}

//export StopMediaStream
func StopMediaStream(streamId *C.char) *C.char {
	id := ""
	if streamId != nil {
		id = C.GoString(streamId)
	}
	return safeCResponse(func() Response {
		return StopMediaStreamInternal(id)
	})
}

//export StopAllMediaStreams
func StopAllMediaStreams() *C.char {
	return safeCResponse(func() Response {
		return StopAllMediaStreamsInternal()
	})
}

//export ListTrash
func ListTrash(remote *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	return safeCResponse(func() Response {
		return ListTrashInternal(rem)
	})
}

//export RestoreTrashItem
func RestoreTrashItem(remote *C.char, itemID *C.char, originalPath *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	id := ""
	if itemID != nil {
		id = C.GoString(itemID)
	}
	orig := ""
	if originalPath != nil {
		orig = C.GoString(originalPath)
	}
	return safeCResponse(func() Response {
		return RestoreTrashItemInternal(rem, id, orig)
	})
}

//export DeleteTrashItem
func DeleteTrashItem(remote *C.char, itemID *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	id := ""
	if itemID != nil {
		id = C.GoString(itemID)
	}
	return safeCResponse(func() Response {
		return DeleteTrashItemInternal(rem, id)
	})
}

//export EmptyTrash
func EmptyTrash(remote *C.char) *C.char {
	rem := ""
	if remote != nil {
		rem = C.GoString(remote)
	}
	return safeCResponse(func() Response {
		return EmptyTrashInternal(rem)
	})
}

var managedTrashEnabled atomic.Bool

// SetManagedTrashEnabledInternal toggles UnifyCloud's opt-in .unifycloud_trash/
// folder for writable remotes that lack a native cloud Trash API.
func SetManagedTrashEnabledInternal(enabled bool) Response {
	managedTrashEnabled.Store(enabled)
	return ResponseSuccess(map[string]bool{
		"enabled": enabled,
	})
}

//export SetManagedTrashEnabled
func SetManagedTrashEnabled(enabled C.int) *C.char {
	return safeCResponse(func() Response {
		return SetManagedTrashEnabledInternal(enabled != 0)
	})
}

func main() {}
