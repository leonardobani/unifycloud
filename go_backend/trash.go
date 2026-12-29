package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"path"
	"sort"
	"strconv"
	"strings"
	"time"
)

const (
	trashRemotePrefix       = "__uc_trash__:"
	trashRequestTimeout     = 20 * time.Second
	trashMaxItems           = 300
	trashMaxMetadataPayload = 4 * 1024 * 1024 // 4 MB safety cap

	oneDriveTrashJournalKey     = "uc_onedrive_trash"
	oneDriveDeltaLinkKey        = "uc_onedrive_delta"
	oneDriveSiteIDKey           = "uc_onedrive_site_id"
	oneDriveWebURLKey           = "uc_onedrive_web_url"
	oneDriveTrashRetention      = 30 * 24 * time.Hour
	oneDriveTrashMaxEntries     = 200
	oneDrivePersonalWebTrashURL = "https://onedrive.live.com/?id=root&qt=recyclebin"
)

// TrashItem represents a deleted file or folder inside a cloud provider's Trash / Recycle Bin.
type TrashItem struct {
	Remote               string `json:"remote"`
	RemoteType           string `json:"remote_type"`
	ID                   string `json:"id"`
	Name                 string `json:"name"`
	OriginalPath         string `json:"original_path,omitempty"`
	IsDir                bool   `json:"is_dir"`
	Size                 int64  `json:"size"`
	ModTime              string `json:"mod_time,omitempty"`
	TrashedTime          string `json:"trashed_time,omitempty"`
	MimeType             string `json:"mime_type,omitempty"`
	WebURL               string `json:"web_url,omitempty"`
	CanRestore           bool   `json:"can_restore"`
	CanDeletePermanently bool   `json:"can_delete_permanently"`
}

// TrashListResponse is returned by ListTrashInternal.
type TrashListResponse struct {
	Items              []TrashItem `json:"items"`
	SupportsEmptyTrash bool        `json:"supports_empty_trash"`
	Warning            string      `json:"warning,omitempty"`
	WebTrashURL        string      `json:"web_trash_url,omitempty"`
}

func stripTrashRemotePrefix(remote string) string {
	trimmed := strings.TrimSpace(remote)
	if strings.HasPrefix(trimmed, trashRemotePrefix) {
		return strings.TrimSpace(strings.TrimPrefix(trimmed, trashRemotePrefix))
	}
	return trimmed
}

func isNativeTrashRemoteType(mem *MemoryStorage, remoteName, remoteType string) bool {
	switch strings.ToLower(strings.TrimSpace(remoteType)) {
	case "drive", "onedrive", "dropbox",
		"mega", "pcloud", "box", "yandex", "kdrive", "seafile",
		"pikpak", "jottacloud",
		"protondrive", "filen", "putio", "mailru":
		return true
	case "webdav":
		return mem != nil && isNextcloudOrOwnCloud(mem, remoteName)
	case "local":
		return isLinuxLocalTrashSupported()
	default:
		return false
	}
}

func isManagedTrashEligibleType(remoteType string) bool {
	t := strings.ToLower(strings.TrimSpace(remoteType))
	switch t {
	case "", "http", "doi", "internetarchive", "google photos":
		return false
	default:
		return true
	}
}

func remoteSupportsTrash(mem *MemoryStorage, remoteName, remoteType string) bool {
	if isNativeTrashRemoteType(mem, remoteName, remoteType) {
		return true
	}
	return managedTrashEnabled.Load() && isManagedTrashEligibleType(remoteType)
}

func isValidTrashEntryID(id string) bool {
	trimmed := strings.TrimSpace(id)
	if trimmed == "" || trimmed == "." || trimmed == ".." {
		return false
	}
	if strings.ContainsAny(trimmed, "/\\\r\n\x00") {
		return false
	}
	return true
}

func isSafeTrashIdentifier(id string) bool {
	trimmed := strings.TrimSpace(id)
	if trimmed == "" || trimmed == "." || trimmed == ".." {
		return false
	}
	if strings.ContainsAny(trimmed, "\r\n\x00") {
		return false
	}
	if containsDotDotSegment(trimmed) {
		return false
	}
	return true
}

// ListTrashInternal lists items currently in the Trash / Recycle Bin for [remote].
func ListTrashInternal(remote string) Response {
	baseRemote := stripTrashRemotePrefix(stripSharedRemotePrefix(remote))
	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote name cannot be empty"))
	}

	mem := getMemStorage()
	if mem == nil {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))
	if !remoteSupportsTrash(mem, baseRemote, remoteType) {
		return ResponseSuccess(TrashListResponse{
			Items:              []TrashItem{},
			SupportsEmptyTrash: false,
		})
	}

	ctx, cancel := context.WithTimeout(context.Background(), trashRequestTimeout)
	defer cancel()

	var (
		res TrashListResponse
		err error
	)
	switch remoteType {
	case "drive":
		res, err = listDriveTrashItems(ctx, mem, baseRemote)
	case "onedrive":
		res, err = listOneDriveTrashItems(ctx, mem, baseRemote)
	case "dropbox":
		res, err = listDropboxTrashItems(ctx, mem, baseRemote)
	case "webdav":
		if isNextcloudOrOwnCloud(mem, baseRemote) {
			res, err = listNextcloudTrashItems(ctx, mem, baseRemote)
		} else {
			res, err = listManagedTrashItems(ctx, baseRemote, remoteType)
		}
	case "mega":
		res, err = listMegaTrashItems(ctx, mem, baseRemote)
	case "pcloud":
		res, err = listPCloudTrashItems(ctx, mem, baseRemote)
	case "box":
		res, err = listBoxTrashItems(ctx, mem, baseRemote)
	case "yandex":
		res, err = listYandexTrashItems(ctx, mem, baseRemote)
	case "kdrive":
		res, err = listKDriveTrashItems(ctx, mem, baseRemote)
	case "seafile":
		res, err = listSeafileTrashItems(ctx, mem, baseRemote)
	case "pikpak":
		res, err = listPikPakTrashItems(ctx, baseRemote)
	case "jottacloud":
		res, err = listJottacloudTrashItems(ctx, baseRemote)
	case "protondrive", "filen", "putio", "mailru":
		res, err = listCleanUpOnlyTrash(remoteType), nil
	case "local":
		if isLinuxLocalTrashSupported() {
			res, err = listLocalOSTrashItems(mem, baseRemote)
		} else if managedTrashEnabled.Load() {
			res, err = listManagedTrashItems(ctx, baseRemote, remoteType)
		} else {
			res = TrashListResponse{Items: []TrashItem{}}
		}
	default:
		if shouldUseManagedTrash(mem, baseRemote, remoteType) {
			res, err = listManagedTrashItems(ctx, baseRemote, remoteType)
		} else {
			res = TrashListResponse{Items: []TrashItem{}}
		}
	}
	if err != nil {
		return ResponseError(err)
	}
	return ResponseSuccess(res)
}

// RestoreTrashItemInternal restores a single trashed item back to its cloud drive.
func RestoreTrashItemInternal(remote, itemID, originalPath string) Response {
	baseRemote := stripTrashRemotePrefix(stripSharedRemotePrefix(remote))
	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote name cannot be empty"))
	}
	trimmedID := strings.TrimSpace(itemID)
	trimmedOrig := strings.TrimSpace(originalPath)

	mem := getMemStorage()
	if mem == nil {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))
	if !remoteSupportsTrash(mem, baseRemote, remoteType) {
		return ResponseError(fmt.Errorf("trash is not supported on remote %q", baseRemote))
	}

	ctx, cancel := context.WithTimeout(context.Background(), trashRequestTimeout)
	defer cancel()

	var err error
	switch remoteType {
	case "drive":
		err = restoreDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "onedrive":
		err = restoreOneDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "dropbox":
		targetPath := trimmedOrig
		if targetPath == "" {
			targetPath = trimmedID
		}
		err = restoreDropboxTrashItem(ctx, mem, baseRemote, targetPath)
	case "webdav":
		if isNextcloudOrOwnCloud(mem, baseRemote) {
			err = restoreNextcloudTrashItem(ctx, mem, baseRemote, trimmedID)
		} else {
			err = restoreManagedTrashItem(ctx, baseRemote, trimmedID)
		}
	case "mega":
		err = restoreMegaTrashItem(ctx, mem, baseRemote, trimmedID)
	case "pcloud":
		err = restorePCloudTrashItem(ctx, mem, baseRemote, trimmedID)
	case "box":
		err = restoreBoxTrashItem(ctx, mem, baseRemote, trimmedID)
	case "yandex":
		err = restoreYandexTrashItem(ctx, mem, baseRemote, trimmedID)
	case "kdrive":
		err = restoreKDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "seafile":
		err = restoreSeafileTrashItem(ctx, mem, baseRemote, trimmedID)
	case "pikpak":
		err = restorePikPakTrashItem(ctx, mem, baseRemote, trimmedID)
	case "jottacloud":
		err = fmt.Errorf("restoring individual deleted files is not supported for Jottacloud; open Trash in browser instead")
	case "protondrive", "filen", "putio", "mailru":
		err = fmt.Errorf("restoring individual deleted files is not supported for %s; open Trash in browser instead", remoteType)
	case "local":
		if isLinuxLocalTrashSupported() {
			err = restoreLocalOSTrashItem(mem, baseRemote, trimmedID, originalPath)
		} else {
			err = restoreManagedTrashItem(ctx, baseRemote, trimmedID)
		}
	default:
		if shouldUseManagedTrash(mem, baseRemote, remoteType) {
			err = restoreManagedTrashItem(ctx, baseRemote, trimmedID)
		} else {
			err = fmt.Errorf("trash restore not supported for type %q", remoteType)
		}
	}
	if err != nil {
		return ResponseError(err)
	}
	return ResponseSuccess(map[string]string{
		"message": "Item restored from trash",
	})
}

// DeleteTrashItemInternal permanently deletes a single item from the cloud Trash.
func DeleteTrashItemInternal(remote, itemID string) Response {
	baseRemote := stripTrashRemotePrefix(stripSharedRemotePrefix(remote))
	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote name cannot be empty"))
	}
	trimmedID := strings.TrimSpace(itemID)

	mem := getMemStorage()
	if mem == nil {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))
	if !remoteSupportsTrash(mem, baseRemote, remoteType) {
		return ResponseError(fmt.Errorf("trash is not supported on remote %q", baseRemote))
	}

	ctx, cancel := context.WithTimeout(context.Background(), trashRequestTimeout)
	defer cancel()

	var err error
	switch remoteType {
	case "drive":
		err = deleteDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "onedrive":
		err = deleteOneDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "webdav":
		if isNextcloudOrOwnCloud(mem, baseRemote) {
			err = deleteNextcloudTrashItem(ctx, mem, baseRemote, trimmedID)
		} else {
			err = deleteManagedTrashItem(ctx, baseRemote, trimmedID)
		}
	case "dropbox":
		err = fmt.Errorf("permanent deletion of individual deleted files is not supported by the Dropbox API")
	case "mega":
		err = deleteMegaTrashItem(ctx, mem, baseRemote, trimmedID)
	case "pcloud":
		err = deletePCloudTrashItem(ctx, mem, baseRemote, trimmedID)
	case "box":
		err = deleteBoxTrashItem(ctx, mem, baseRemote, trimmedID)
	case "yandex":
		err = deleteYandexTrashItem(ctx, mem, baseRemote, trimmedID)
	case "kdrive":
		err = deleteKDriveTrashItem(ctx, mem, baseRemote, trimmedID)
	case "seafile":
		err = fmt.Errorf("permanent deletion of individual trash items is not supported by the Seafile API")
	case "pikpak":
		err = deletePikPakTrashItem(ctx, baseRemote, trimmedID)
	case "jottacloud", "protondrive", "filen", "putio", "mailru":
		err = fmt.Errorf("permanent deletion of individual deleted files is not supported for %s", remoteType)
	case "local":
		if isLinuxLocalTrashSupported() {
			err = deleteLocalOSTrashItem(mem, baseRemote, trimmedID)
		} else {
			err = deleteManagedTrashItem(ctx, baseRemote, trimmedID)
		}
	default:
		if shouldUseManagedTrash(mem, baseRemote, remoteType) {
			err = deleteManagedTrashItem(ctx, baseRemote, trimmedID)
		} else {
			err = fmt.Errorf("permanent trash deletion not supported for type %q", remoteType)
		}
	}
	if err != nil {
		return ResponseError(err)
	}
	return ResponseSuccess(map[string]string{
		"message": "Item permanently deleted",
	})
}

// EmptyTrashInternal permanently deletes all items in the cloud Trash where supported.
func EmptyTrashInternal(remote string) Response {
	baseRemote := stripTrashRemotePrefix(stripSharedRemotePrefix(remote))
	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote name cannot be empty"))
	}

	mem := getMemStorage()
	if mem == nil {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))
	if !remoteSupportsTrash(mem, baseRemote, remoteType) {
		return ResponseError(fmt.Errorf("trash is not supported on remote %q", baseRemote))
	}

	ctx, cancel := context.WithTimeout(context.Background(), trashRequestTimeout)
	defer cancel()

	var err error
	switch remoteType {
	case "drive":
		err = emptyDriveTrash(ctx, mem, baseRemote)
	case "onedrive":
		err = fmt.Errorf("emptying OneDrive Recycle Bin is not supported by the Microsoft Graph API; open it in browser instead")
	case "webdav":
		if isNextcloudOrOwnCloud(mem, baseRemote) {
			err = emptyNextcloudTrash(ctx, mem, baseRemote)
		} else {
			err = emptyManagedTrash(ctx, baseRemote)
		}
	case "dropbox":
		err = fmt.Errorf("emptying trash is not supported by the Dropbox API")
	case "mega":
		err = emptyMegaTrash(ctx, mem, baseRemote)
	case "pcloud":
		err = emptyPCloudTrash(ctx, mem, baseRemote)
	case "box":
		err = emptyBoxTrash(ctx, mem, baseRemote)
	case "yandex":
		err = emptyYandexTrash(ctx, mem, baseRemote)
	case "kdrive":
		err = emptyKDriveTrash(ctx, mem, baseRemote)
	case "seafile":
		err = emptySeafileTrash(ctx, mem, baseRemote)
	case "pikpak", "jottacloud", "protondrive", "filen", "putio", "mailru":
		err = emptyViaRcloneCleanUp(ctx, baseRemote)
	case "local":
		if isLinuxLocalTrashSupported() {
			err = emptyLocalOSTrash(mem, baseRemote)
		} else {
			err = emptyManagedTrash(ctx, baseRemote)
		}
	default:
		if shouldUseManagedTrash(mem, baseRemote, remoteType) {
			err = emptyManagedTrash(ctx, baseRemote)
		} else {
			err = fmt.Errorf("empty trash not supported for type %q", remoteType)
		}
	}
	if err != nil {
		return ResponseError(err)
	}
	return ResponseSuccess(map[string]string{
		"message": "Trash emptied successfully",
	})
}

// --- Google Drive Trash ---

func listDriveTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("drive trash auth error: %w", err)
	}

	const (
		fields             = "nextPageToken,files(id,name,mimeType,size,modifiedTime,trashedTime,explicitlyTrashed,webViewLink,capabilities(canUntrash,canDelete))"
		maxDriveTrashPages = 10
	)
	items := make([]TrashItem, 0)
	pageToken := ""
	truncated := false

	for pageNum := 0; pageNum < maxDriveTrashPages && len(items) < trashMaxItems; pageNum++ {
		params := url.Values{}
		params.Set("q", "trashed=true")
		params.Set("fields", fields)
		params.Set("pageSize", "100")
		// Google Drive API v3 does not accept "trashedTime" in orderBy (returns HTTP 400);
		// use valid server-side ordering and sort by trashedTime locally after fetching.
		params.Set("orderBy", "modifiedTime desc,name")
		params.Set("supportsAllDrives", "true")
		params.Set("includeItemsFromAllDrives", "true")
		if pageToken != "" {
			params.Set("pageToken", pageToken)
		}

		reqURL := fmt.Sprintf("%s/drive/v3/files?%s", strings.TrimRight(driveAPIBaseURL, "/"), params.Encode())
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
		if err != nil {
			return TrashListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return TrashListResponse{}, fmt.Errorf("drive trash list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil {
			return TrashListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return TrashListResponse{}, fmt.Errorf("drive trash list HTTP %d", resp.StatusCode)
		}

		var page struct {
			NextPageToken string `json:"nextPageToken"`
			Files         []struct {
				ID                string `json:"id"`
				Name              string `json:"name"`
				MimeType          string `json:"mimeType"`
				Size              string `json:"size"`
				ModifiedTime      string `json:"modifiedTime"`
				TrashedTime       string `json:"trashedTime"`
				ExplicitlyTrashed *bool  `json:"explicitlyTrashed"`
				WebViewLink       string `json:"webViewLink"`
				Capabilities      *struct {
					CanUntrash *bool `json:"canUntrash"`
					CanDelete  *bool `json:"canDelete"`
				} `json:"capabilities"`
			} `json:"files"`
		}
		if err := json.Unmarshal(body, &page); err != nil {
			return TrashListResponse{}, fmt.Errorf("drive trash parse error: %w", err)
		}

		for _, f := range page.Files {
			if len(items) >= trashMaxItems {
				break
			}
			// Skip children that were only recursively trashed with a parent folder.
			if f.ExplicitlyTrashed != nil && !*f.ExplicitlyTrashed && strings.TrimSpace(f.TrashedTime) == "" {
				continue
			}
			id := strings.TrimSpace(f.ID)
			name := strings.TrimSpace(f.Name)
			if id == "" || name == "" {
				continue
			}
			sizeVal, _ := strconv.ParseInt(strings.TrimSpace(f.Size), 10, 64)
			isDir := strings.EqualFold(f.MimeType, "application/vnd.google-apps.folder")
			canRestore := true
			canDelete := true
			if f.Capabilities != nil {
				if f.Capabilities.CanUntrash != nil {
					canRestore = *f.Capabilities.CanUntrash
				}
				if f.Capabilities.CanDelete != nil {
					canDelete = *f.Capabilities.CanDelete
				}
			}

			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           "drive",
				ID:                   id,
				Name:                 name,
				IsDir:                isDir,
				Size:                 sizeVal,
				ModTime:              f.ModifiedTime,
				TrashedTime:          f.TrashedTime,
				MimeType:             f.MimeType,
				WebURL:               f.WebViewLink,
				CanRestore:           canRestore,
				CanDeletePermanently: canDelete,
			})
		}

		if strings.TrimSpace(page.NextPageToken) == "" {
			pageToken = ""
			break
		}
		pageToken = page.NextPageToken
	}
	if pageToken != "" {
		truncated = true
	}

	sort.SliceStable(items, func(i, j int) bool {
		ti := strings.TrimSpace(items[i].TrashedTime)
		if ti == "" {
			ti = strings.TrimSpace(items[i].ModTime)
		}
		tj := strings.TrimSpace(items[j].TrashedTime)
		if tj == "" {
			tj = strings.TrimSpace(items[j].ModTime)
		}
		if ti != tj {
			return ti > tj
		}
		return strings.ToLower(items[i].Name) < strings.ToLower(items[j].Name)
	})

	warning := ""
	if truncated {
		warning = fmt.Sprintf("Showing first %d trashed items; additional older trash items were skipped.", len(items))
	}

	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
		Warning:            warning,
	}, nil
}

func restoreDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid drive trash item id %q", itemID)
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("drive trash restore auth error: %w", err)
	}
	reqURL := fmt.Sprintf(
		"%s/drive/v3/files/%s?supportsAllDrives=true",
		strings.TrimRight(driveAPIBaseURL, "/"),
		url.PathEscape(itemID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodPatch, reqURL, bytes.NewBufferString(`{"trashed":false}`))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("drive trash restore failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("drive trash restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func deleteDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid drive trash item id %q", itemID)
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("drive trash delete auth error: %w", err)
	}
	reqURL := fmt.Sprintf(
		"%s/drive/v3/files/%s?supportsAllDrives=true",
		strings.TrimRight(driveAPIBaseURL, "/"),
		url.PathEscape(itemID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, reqURL, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("drive permanent delete failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("drive permanent delete HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptyDriveTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("drive empty trash auth error: %w", err)
	}
	reqURL := fmt.Sprintf("%s/drive/v3/files/trash", strings.TrimRight(driveAPIBaseURL, "/"))
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, reqURL, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("drive empty trash failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("drive empty trash HTTP %d", resp.StatusCode)
	}
	return nil
}

// --- Microsoft OneDrive Trash (Business/SharePoint native + Personal delta/journal/restore) ---

type oneDriveDriveMeta struct {
	DriveID     string
	DriveType   string
	SiteID      string
	WebURL      string
	WebTrashURL string
}

func resolveOneDriveGraphBase(mem *MemoryStorage, remote string) string {
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	if strings.HasSuffix(graphRoot, "/v1.0") {
		return strings.TrimSuffix(graphRoot, "/v1.0")
	}
	if strings.HasSuffix(graphRoot, "/v2.0") {
		return strings.TrimSuffix(graphRoot, "/v2.0")
	}
	return strings.TrimRight(graphRoot, "/")
}

func oneDriveDriveEndpointPrefix(graphRoot, driveID string) string {
	id := strings.TrimSpace(driveID)
	if id != "" {
		return fmt.Sprintf("%s/drives/%s", strings.TrimRight(graphRoot, "/"), url.PathEscape(id))
	}
	return fmt.Sprintf("%s/me/drive", strings.TrimRight(graphRoot, "/"))
}

func buildOneDriveWebTrashURL(driveType, driveWebURL string) string {
	dt := strings.ToLower(strings.TrimSpace(driveType))
	if dt == "business" || dt == "documentlibrary" {
		raw := strings.TrimSpace(driveWebURL)
		if u, err := url.Parse(raw); err == nil &&
			strings.EqualFold(u.Scheme, "https") &&
			u.Host != "" {
			cleanPath := strings.TrimRight(u.Path, "/")
			for _, suffix := range []string{"/Documents", "/Shared Documents", "/Shared%20Documents"} {
				if strings.HasSuffix(strings.ToLower(cleanPath), strings.ToLower(suffix)) {
					cleanPath = cleanPath[:len(cleanPath)-len(suffix)]
					break
				}
			}
			u.Path = strings.TrimRight(cleanPath, "/") + "/_layouts/15/AdminRecycleBin.aspx"
			u.RawQuery = ""
			u.Fragment = ""
			return u.String()
		}
	}
	return oneDrivePersonalWebTrashURL
}

func resolveOneDriveDriveMeta(ctx context.Context, client *http.Client, mem *MemoryStorage, remote string) oneDriveDriveMeta {
	driveID, _ := mem.GetValue(remote, "drive_id")
	driveType, _ := mem.GetValue(remote, "drive_type")
	siteID, _ := mem.GetValue(remote, oneDriveSiteIDKey)
	webURL, _ := mem.GetValue(remote, oneDriveWebURLKey)

	driveID = strings.TrimSpace(driveID)
	driveType = strings.ToLower(strings.TrimSpace(driveType))
	siteID = strings.TrimSpace(siteID)
	webURL = strings.TrimSpace(webURL)

	needsLookup := driveType == "" ||
		((driveType == "business" || driveType == "documentlibrary") && (siteID == "" || webURL == ""))

	if needsLookup && client != nil {
		graphRoot := resolveOneDriveGraphRoot(mem, remote)
		metaURL := oneDriveDriveEndpointPrefix(graphRoot, driveID) + "?$select=id,driveType,webUrl,sharepointIds"
		if req, err := http.NewRequestWithContext(ctx, http.MethodGet, metaURL, nil); err == nil {
			if resp, doErr := client.Do(req); doErr == nil {
				body, readErr := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
				resp.Body.Close()
				if readErr == nil && resp.StatusCode >= 200 && resp.StatusCode < 300 {
					var info struct {
						ID            string `json:"id"`
						DriveType     string `json:"driveType"`
						WebURL        string `json:"webUrl"`
						SharePointIDs *struct {
							SiteID string `json:"siteId"`
						} `json:"sharepointIds"`
					}
					if json.Unmarshal(body, &info) == nil {
						if driveID == "" && strings.TrimSpace(info.ID) != "" {
							driveID = strings.TrimSpace(info.ID)
						}
						if strings.TrimSpace(info.DriveType) != "" {
							driveType = strings.ToLower(strings.TrimSpace(info.DriveType))
							mem.SetValue(remote, "drive_type", driveType)
						}
						if strings.TrimSpace(info.WebURL) != "" {
							webURL = strings.TrimSpace(info.WebURL)
							mem.SetValue(remote, oneDriveWebURLKey, webURL)
						}
						if info.SharePointIDs != nil && strings.TrimSpace(info.SharePointIDs.SiteID) != "" {
							siteID = strings.TrimSpace(info.SharePointIDs.SiteID)
							mem.SetValue(remote, oneDriveSiteIDKey, siteID)
						}
					}
				}
			}
		}
	}

	return oneDriveDriveMeta{
		DriveID:     driveID,
		DriveType:   driveType,
		SiteID:      siteID,
		WebURL:      webURL,
		WebTrashURL: buildOneDriveWebTrashURL(driveType, webURL),
	}
}

func loadOneDriveTrashJournal(mem *MemoryStorage, remote string) []TrashItem {
	if mem == nil {
		return nil
	}
	rawEnc, ok := mem.GetValue(remote, oneDriveTrashJournalKey)
	if !ok || strings.TrimSpace(rawEnc) == "" {
		return nil
	}
	rawJSON, err := base64.StdEncoding.DecodeString(strings.TrimSpace(rawEnc))
	if err != nil || len(rawJSON) == 0 {
		return nil
	}
	var entries []TrashItem
	if err := json.Unmarshal(rawJSON, &entries); err != nil {
		return nil
	}
	cutoff := time.Now().UTC().Add(-oneDriveTrashRetention)
	pruned := make([]TrashItem, 0, len(entries))
	for _, e := range entries {
		if strings.TrimSpace(e.ID) == "" || strings.TrimSpace(e.Name) == "" {
			continue
		}
		if e.TrashedTime != "" {
			if t, tErr := time.Parse(time.RFC3339, e.TrashedTime); tErr == nil && t.Before(cutoff) {
				continue
			}
		}
		e.Remote = remote
		e.RemoteType = "onedrive"
		e.CanRestore = true
		e.CanDeletePermanently = false
		pruned = append(pruned, e)
	}
	return pruned
}

func saveOneDriveTrashJournal(mem *MemoryStorage, remote string, entries []TrashItem) {
	if mem == nil {
		return
	}
	cutoff := time.Now().UTC().Add(-oneDriveTrashRetention)
	byID := make(map[string]TrashItem, len(entries))
	for _, e := range entries {
		id := strings.TrimSpace(e.ID)
		if id == "" || strings.TrimSpace(e.Name) == "" {
			continue
		}
		if e.TrashedTime != "" {
			if t, tErr := time.Parse(time.RFC3339, e.TrashedTime); tErr == nil && t.Before(cutoff) {
				continue
			}
		}
		e.ID = id
		e.Remote = remote
		e.RemoteType = "onedrive"
		e.CanRestore = true
		e.CanDeletePermanently = false
		byID[id] = e
	}
	deduped := make([]TrashItem, 0, len(byID))
	for _, e := range byID {
		deduped = append(deduped, e)
	}
	sort.SliceStable(deduped, func(i, j int) bool {
		ti := strings.TrimSpace(deduped[i].TrashedTime)
		if ti == "" {
			ti = strings.TrimSpace(deduped[i].ModTime)
		}
		tj := strings.TrimSpace(deduped[j].TrashedTime)
		if tj == "" {
			tj = strings.TrimSpace(deduped[j].ModTime)
		}
		if ti != tj {
			return ti > tj
		}
		return strings.ToLower(deduped[i].Name) < strings.ToLower(deduped[j].Name)
	})
	if len(deduped) > oneDriveTrashMaxEntries {
		deduped = deduped[:oneDriveTrashMaxEntries]
	}
	if len(deduped) == 0 {
		mem.DeleteKey(remote, oneDriveTrashJournalKey)
		return
	}
	rawJSON, err := json.Marshal(deduped)
	if err != nil {
		return
	}
	mem.SetValue(remote, oneDriveTrashJournalKey, base64.StdEncoding.EncodeToString(rawJSON))
}

func recordOneDriveDeletedItem(mem *MemoryStorage, remote string, item TrashItem) {
	if mem == nil || strings.TrimSpace(item.ID) == "" {
		return
	}
	if item.TrashedTime == "" {
		item.TrashedTime = time.Now().UTC().Format(time.RFC3339)
	}
	item.Remote = remote
	item.RemoteType = "onedrive"
	item.CanRestore = true
	item.CanDeletePermanently = false
	entries := loadOneDriveTrashJournal(mem, remote)
	entries = append(entries, item)
	saveOneDriveTrashJournal(mem, remote, entries)
}

func removeOneDriveTrashJournalItem(mem *MemoryStorage, remote, itemID string) {
	if mem == nil || strings.TrimSpace(itemID) == "" {
		return
	}
	entries := loadOneDriveTrashJournal(mem, remote)
	filtered := make([]TrashItem, 0, len(entries))
	for _, e := range entries {
		if e.ID != itemID {
			filtered = append(filtered, e)
		}
	}
	saveOneDriveTrashJournal(mem, remote, filtered)
}

func captureOneDriveItemBeforeDelete(ctx context.Context, mem *MemoryStorage, remote, rawPath string) *TrashItem {
	if mem == nil {
		return nil
	}
	cleanRel := strings.TrimLeft(sanitizeRelativePath(rawPath), "/")
	if cleanRel == "" {
		return nil
	}
	lookupCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()

	client, err := buildOAuthRemoteClient(lookupCtx, remote, mem, "onedrive", 5*time.Second)
	if err != nil {
		return nil
	}
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	driveID, _ := mem.GetValue(remote, "drive_id")
	metaURL := fmt.Sprintf(
		"%s/root:/%s:?$select=id,name,size,lastModifiedDateTime,webUrl,folder,file",
		oneDriveDriveEndpointPrefix(graphRoot, driveID),
		escapeURLPathSegments(cleanRel),
	)
	req, err := http.NewRequestWithContext(lookupCtx, http.MethodGet, metaURL, nil)
	if err != nil {
		return nil
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return nil
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
	if err != nil {
		return nil
	}
	var item struct {
		ID                   string `json:"id"`
		Name                 string `json:"name"`
		Size                 int64  `json:"size"`
		LastModifiedDateTime string `json:"lastModifiedDateTime"`
		WebURL               string `json:"webUrl"`
		Folder               *struct {
			ChildCount int `json:"childCount"`
		} `json:"folder"`
		File *struct {
			MimeType string `json:"mimeType"`
		} `json:"file"`
	}
	if err := json.Unmarshal(body, &item); err != nil || strings.TrimSpace(item.ID) == "" {
		return nil
	}
	name := strings.TrimSpace(item.Name)
	if name == "" {
		name = path.Base(cleanRel)
	}
	mimeType := ""
	if item.File != nil {
		mimeType = strings.TrimSpace(item.File.MimeType)
	}
	return &TrashItem{
		Remote:               remote,
		RemoteType:           "onedrive",
		ID:                   strings.TrimSpace(item.ID),
		Name:                 name,
		OriginalPath:         cleanRel,
		IsDir:                item.Folder != nil,
		Size:                 item.Size,
		ModTime:              strings.TrimSpace(item.LastModifiedDateTime),
		TrashedTime:          time.Now().UTC().Format(time.RFC3339),
		MimeType:             mimeType,
		WebURL:               strings.TrimSpace(item.WebURL),
		CanRestore:           true,
		CanDeletePermanently: false,
	}
}

func syncOneDriveDeltaDeletions(ctx context.Context, client *http.Client, mem *MemoryStorage, remote, graphRoot, driveID string) {
	if client == nil || mem == nil {
		return
	}
	drivePrefix := oneDriveDriveEndpointPrefix(graphRoot, driveID)
	savedDelta, _ := mem.GetValue(remote, oneDriveDeltaLinkKey)
	savedDelta = strings.TrimSpace(savedDelta)

	if savedDelta == "" {
		// Initialize lightweight delta baseline without crawling the entire drive.
		initURL := drivePrefix + "/root/delta?token=latest"
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, initURL, nil)
		if err != nil {
			return
		}
		resp, err := client.Do(req)
		if err != nil {
			return
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
		resp.Body.Close()
		if readErr != nil || resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return
		}
		var page struct {
			DeltaLink string `json:"@odata.deltaLink"`
		}
		if json.Unmarshal(body, &page) == nil && strings.TrimSpace(page.DeltaLink) != "" {
			if validLink, vErr := validateOneDriveNextLink(graphRoot, page.DeltaLink); vErr == nil {
				mem.SetValue(remote, oneDriveDeltaLinkKey, validLink)
			}
		}
		return
	}

	reqURL, err := validateOneDriveNextLink(graphRoot, savedDelta)
	if err != nil {
		mem.DeleteKey(remote, oneDriveDeltaLinkKey)
		return
	}

	journal := loadOneDriveTrashJournal(mem, remote)
	byID := make(map[string]TrashItem, len(journal))
	for _, e := range journal {
		byID[e.ID] = e
	}
	dirty := false

	const maxDeltaPages = 5
	for pageNum := 0; pageNum < maxDeltaPages && reqURL != ""; pageNum++ {
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
		if reqErr != nil {
			break
		}
		resp, doErr := client.Do(req)
		if doErr != nil {
			break
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil {
			break
		}
		if resp.StatusCode == http.StatusGone {
			// Delta token expired; reset baseline cleanly for next call.
			mem.DeleteKey(remote, oneDriveDeltaLinkKey)
			break
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			break
		}

		var page struct {
			Value []struct {
				ID                   string `json:"id"`
				Name                 string `json:"name"`
				Size                 int64  `json:"size"`
				LastModifiedDateTime string `json:"lastModifiedDateTime"`
				WebURL               string `json:"webUrl"`
				Deleted              *struct {
					State string `json:"state"`
				} `json:"deleted"`
				Folder *struct{} `json:"folder"`
				File   *struct {
					MimeType string `json:"mimeType"`
				} `json:"file"`
				ParentReference *struct {
					Path string `json:"path"`
				} `json:"parentReference"`
			} `json:"value"`
			NextLink  string `json:"@odata.nextLink"`
			DeltaLink string `json:"@odata.deltaLink"`
		}
		if err := json.Unmarshal(body, &page); err != nil {
			break
		}

		for _, item := range page.Value {
			id := strings.TrimSpace(item.ID)
			if id == "" {
				continue
			}
			if item.Deleted != nil {
				existing, exists := byID[id]
				name := strings.TrimSpace(item.Name)
				if name == "" && exists {
					name = existing.Name
				}
				if name == "" {
					continue
				}
				origPath := existing.OriginalPath
				if origPath == "" && item.ParentReference != nil {
					pRaw := strings.TrimSpace(item.ParentReference.Path)
					if idx := strings.Index(pRaw, "root:"); idx >= 0 {
						relDir := strings.Trim(pRaw[idx+len("root:"):], "/")
						if relDir != "" {
							origPath = relDir + "/" + name
						} else {
							origPath = name
						}
					}
				}
				size := item.Size
				if size == 0 && exists {
					size = existing.Size
				}
				mimeType := existing.MimeType
				if item.File != nil && strings.TrimSpace(item.File.MimeType) != "" {
					mimeType = strings.TrimSpace(item.File.MimeType)
				}
				trashedAt := existing.TrashedTime
				if trashedAt == "" {
					trashedAt = strings.TrimSpace(item.LastModifiedDateTime)
				}
				if trashedAt == "" {
					trashedAt = time.Now().UTC().Format(time.RFC3339)
				}
				byID[id] = TrashItem{
					Remote:               remote,
					RemoteType:           "onedrive",
					ID:                   id,
					Name:                 name,
					OriginalPath:         origPath,
					IsDir:                item.Folder != nil || existing.IsDir,
					Size:                 size,
					ModTime:              strings.TrimSpace(item.LastModifiedDateTime),
					TrashedTime:          trashedAt,
					MimeType:             mimeType,
					WebURL:               strings.TrimSpace(item.WebURL),
					CanRestore:           true,
					CanDeletePermanently: false,
				}
				dirty = true
			} else if _, exists := byID[id]; exists {
				// Item was restored externally; drop from trash journal.
				delete(byID, id)
				dirty = true
			}
		}

		if strings.TrimSpace(page.DeltaLink) != "" {
			if validLink, vErr := validateOneDriveNextLink(graphRoot, page.DeltaLink); vErr == nil {
				mem.SetValue(remote, oneDriveDeltaLinkKey, validLink)
			}
			reqURL = ""
		} else if strings.TrimSpace(page.NextLink) != "" {
			validNext, vErr := validateOneDriveNextLink(graphRoot, page.NextLink)
			if vErr != nil {
				break
			}
			reqURL = validNext
		} else {
			reqURL = ""
		}
	}

	if dirty {
		merged := make([]TrashItem, 0, len(byID))
		for _, e := range byID {
			merged = append(merged, e)
		}
		saveOneDriveTrashJournal(mem, remote, merged)
	}
}

func listOneDriveBusinessTrash(ctx context.Context, client *http.Client, graphBase, remote, siteID, webTrashURL string) (TrashListResponse, bool, error) {
	reqURL := fmt.Sprintf(
		"%s/beta/sites/%s/recycleBin/items?$top=200",
		strings.TrimRight(graphBase, "/"),
		url.PathEscape(siteID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
	if err != nil {
		return TrashListResponse{}, false, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return TrashListResponse{}, false, fmt.Errorf("onedrive business trash list failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
	resp.Body.Close()
	if readErr != nil {
		return TrashListResponse{}, false, readErr
	}
	if resp.StatusCode == http.StatusUnauthorized ||
		resp.StatusCode == http.StatusForbidden ||
		resp.StatusCode == http.StatusNotFound ||
		resp.StatusCode == http.StatusNotImplemented {
		// Tenant or token does not permit SharePoint beta recycleBin endpoint; fall back cleanly.
		return TrashListResponse{}, true, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return TrashListResponse{}, false, fmt.Errorf("onedrive business trash list HTTP %d", resp.StatusCode)
	}

	var page struct {
		Value []struct {
			ID                  string `json:"id"`
			Name                string `json:"name"`
			Title               string `json:"title"`
			Size                int64  `json:"size"`
			DeletedDateTime     string `json:"deletedDateTime"`
			DeletedFromLocation string `json:"deletedFromLocation"`
			ItemType            string `json:"itemType"`
		} `json:"value"`
	}
	if err := json.Unmarshal(body, &page); err != nil {
		return TrashListResponse{}, false, fmt.Errorf("onedrive business trash parse error: %w", err)
	}

	items := make([]TrashItem, 0, len(page.Value))
	for _, f := range page.Value {
		if len(items) >= trashMaxItems {
			break
		}
		id := strings.TrimSpace(f.ID)
		name := strings.TrimSpace(f.Name)
		if name == "" {
			name = strings.TrimSpace(f.Title)
		}
		if id == "" || name == "" {
			continue
		}
		origPath := strings.TrimLeft(strings.TrimSpace(f.DeletedFromLocation), "/")
		if origPath != "" && !strings.HasSuffix(origPath, "/"+name) && origPath != name {
			origPath = origPath + "/" + name
		}
		isDir := strings.EqualFold(strings.TrimSpace(f.ItemType), "folder")
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "onedrive",
			ID:                   id,
			Name:                 name,
			OriginalPath:         origPath,
			IsDir:                isDir,
			Size:                 f.Size,
			ModTime:              strings.TrimSpace(f.DeletedDateTime),
			TrashedTime:          strings.TrimSpace(f.DeletedDateTime),
			CanRestore:           true,
			CanDeletePermanently: true,
		})
	}

	sort.SliceStable(items, func(i, j int) bool {
		if items[i].TrashedTime != items[j].TrashedTime {
			return items[i].TrashedTime > items[j].TrashedTime
		}
		return strings.ToLower(items[i].Name) < strings.ToLower(items[j].Name)
	})

	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: false,
		WebTrashURL:        webTrashURL,
	}, false, nil
}

func listOneDriveTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("onedrive trash auth error: %w", err)
	}

	meta := resolveOneDriveDriveMeta(ctx, client, mem, remote)
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	graphBase := resolveOneDriveGraphBase(mem, remote)

	if (meta.DriveType == "business" || meta.DriveType == "documentlibrary") && meta.SiteID != "" {
		res, fallbackNeeded, bErr := listOneDriveBusinessTrash(ctx, client, graphBase, remote, meta.SiteID, meta.WebTrashURL)
		if bErr != nil {
			return TrashListResponse{}, bErr
		}
		if !fallbackNeeded {
			return res, nil
		}
	}

	// OneDrive Personal (or restricted Business tenant): sync incremental Graph delta + local delete journal.
	syncOneDriveDeltaDeletions(ctx, client, mem, remote, graphRoot, meta.DriveID)
	items := loadOneDriveTrashJournal(mem, remote)
	if items == nil {
		items = []TrashItem{}
	}

	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: false,
		WebTrashURL:        meta.WebTrashURL,
	}, nil
}

func restoreOneDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid onedrive trash item id %q", itemID)
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("onedrive trash restore auth error: %w", err)
	}

	meta := resolveOneDriveDriveMeta(ctx, client, mem, remote)
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	graphBase := resolveOneDriveGraphBase(mem, remote)

	if (meta.DriveType == "business" || meta.DriveType == "documentlibrary") && meta.SiteID != "" {
		payload, _ := json.Marshal(map[string][]string{"ids": {itemID}})
		bizURL := fmt.Sprintf(
			"%s/beta/sites/%s/recycleBin/items/restore",
			strings.TrimRight(graphBase, "/"),
			url.PathEscape(meta.SiteID),
		)
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodPost, bizURL, bytes.NewReader(payload))
		if reqErr == nil {
			req.Header.Set("Content-Type", "application/json")
			resp, doErr := client.Do(req)
			if doErr == nil {
				_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
				resp.Body.Close()
				if resp.StatusCode >= 200 && resp.StatusCode < 300 {
					removeOneDriveTrashJournalItem(mem, remote, itemID)
					return nil
				}
				if resp.StatusCode != http.StatusForbidden &&
					resp.StatusCode != http.StatusNotFound &&
					resp.StatusCode != http.StatusNotImplemented {
					return fmt.Errorf("onedrive business trash restore HTTP %d", resp.StatusCode)
				}
			}
		}
	}

	restoreURL := fmt.Sprintf(
		"%s/items/%s/restore",
		oneDriveDriveEndpointPrefix(graphRoot, meta.DriveID),
		url.PathEscape(itemID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, restoreURL, bytes.NewBufferString(`{}`))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("onedrive trash restore failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode == http.StatusNotFound {
		removeOneDriveTrashJournalItem(mem, remote, itemID)
		return fmt.Errorf("item is no longer in OneDrive Recycle Bin (it may have been permanently deleted or already restored)")
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("onedrive trash restore HTTP %d", resp.StatusCode)
	}
	removeOneDriveTrashJournalItem(mem, remote, itemID)
	return nil
}

func deleteOneDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid onedrive trash item id %q", itemID)
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("onedrive trash delete auth error: %w", err)
	}
	meta := resolveOneDriveDriveMeta(ctx, client, mem, remote)
	if (meta.DriveType == "business" || meta.DriveType == "documentlibrary") && meta.SiteID != "" {
		graphBase := resolveOneDriveGraphBase(mem, remote)
		payload, _ := json.Marshal(map[string][]string{"ids": {itemID}})
		delURL := fmt.Sprintf(
			"%s/beta/sites/%s/recycleBin/items/delete",
			strings.TrimRight(graphBase, "/"),
			url.PathEscape(meta.SiteID),
		)
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodPost, delURL, bytes.NewReader(payload))
		if reqErr != nil {
			return reqErr
		}
		req.Header.Set("Content-Type", "application/json")
		resp, doErr := client.Do(req)
		if doErr != nil {
			return fmt.Errorf("onedrive business trash delete failed: %w", doErr)
		}
		defer resp.Body.Close()
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return fmt.Errorf("onedrive business trash delete HTTP %d", resp.StatusCode)
		}
		removeOneDriveTrashJournalItem(mem, remote, itemID)
		return nil
	}
	return fmt.Errorf("permanent deletion of individual recycled items is not supported by the OneDrive Personal API; open Recycle Bin in browser instead")
}

// --- Nextcloud / OwnCloud WebDAV Trashbin ---

func buildNextcloudTrashBaseURL(mem *MemoryStorage, remote string) (*url.URL, bool) {
	rawURL, ok := mem.GetValue(remote, "url")
	if !ok || strings.TrimSpace(rawURL) == "" {
		return nil, false
	}
	u, basePath, _, parsed := parseNextcloudWebdavURL(rawURL)
	if !parsed {
		return nil, false
	}

	user, _ := mem.GetValue(remote, "user")
	user = strings.TrimSpace(user)
	if user == "" {
		// Fallback: extract username from /remote.php/dav/files/<user>/...
		lowerPath := strings.ToLower(u.Path)
		if idx := strings.Index(lowerPath, "/remote.php/dav/files/"); idx >= 0 {
			after := strings.TrimLeft(u.Path[idx+len("/remote.php/dav/files/"):], "/")
			if slash := strings.Index(after, "/"); slash >= 0 {
				user = strings.TrimSpace(after[:slash])
			} else {
				user = strings.TrimSpace(after)
			}
		}
	}
	if user == "" {
		return nil, false
	}

	trashURL := *u
	trashURL.RawQuery = ""
	trashURL.Fragment = ""
	trashURL.Path = strings.TrimRight(basePath, "/") + "/remote.php/dav/trashbin/" + url.PathEscape(user)
	return &trashURL, true
}

func listNextcloudTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	trashBase, ok := buildNextcloudTrashBaseURL(mem, remote)
	if !ok {
		return TrashListResponse{Items: []TrashItem{}, SupportsEmptyTrash: false}, nil
	}
	trashCollectionURL := *trashBase
	trashCollectionURL.Path = strings.TrimRight(trashBase.Path, "/") + "/trash"

	const propfindBody = `<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">
  <d:prop>
    <d:resourcetype/>
    <d:getcontentlength/>
    <d:getcontenttype/>
    <oc:size/>
    <nc:trashbin-filename/>
    <nc:trashbin-original-location/>
    <nc:trashbin-deletion-time/>
  </d:prop>
</d:propfind>`

	req, err := http.NewRequestWithContext(ctx, "PROPFIND", trashCollectionURL.String(), bytes.NewBufferString(propfindBody))
	if err != nil {
		return TrashListResponse{}, err
	}
	req.Header.Set("Depth", "1")
	req.Header.Set("Content-Type", "application/xml; charset=utf-8")
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainHTTPClient(trashRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("nextcloud trash list failed: %w", err)
	}
	defer resp.Body.Close()
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
	if readErr != nil {
		return TrashListResponse{}, readErr
	}
	if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
		return TrashListResponse{
			Items:              []TrashItem{},
			SupportsEmptyTrash: false,
			Warning:            fmt.Sprintf("Nextcloud trashbin endpoint unavailable (HTTP %d)", resp.StatusCode),
		}, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return TrashListResponse{}, fmt.Errorf("nextcloud trash list HTTP %d", resp.StatusCode)
	}

	type ncProp struct {
		ResourceType struct {
			Collection *struct{} `xml:"collection"`
		} `xml:"resourcetype"`
		ContentLength    string `xml:"getcontentlength"`
		ContentType      string `xml:"getcontenttype"`
		OCSize           string `xml:"size"`
		TrashFilename    string `xml:"trashbin-filename"`
		OriginalLocation string `xml:"trashbin-original-location"`
		DeletionTime     string `xml:"trashbin-deletion-time"`
	}
	type ncResponse struct {
		Href      string `xml:"href"`
		PropStats []struct {
			Prop   ncProp `xml:"prop"`
			Status string `xml:"status"`
		} `xml:"propstat"`
	}
	var multiStatus struct {
		Responses []ncResponse `xml:"response"`
	}
	if err := xml.Unmarshal(body, &multiStatus); err != nil {
		return TrashListResponse{
			Items:              []TrashItem{},
			SupportsEmptyTrash: false,
			Warning:            "Nextcloud server did not return valid WebDAV XML for trashbin",
		}, nil
	}

	items := make([]TrashItem, 0, len(multiStatus.Responses))
	collectionPathClean := strings.TrimRight(trashCollectionURL.Path, "/")

	for _, entry := range multiStatus.Responses {
		if len(items) >= trashMaxItems {
			break
		}
		href := strings.TrimSpace(entry.Href)
		if href == "" {
			continue
		}
		decodedHref := href
		if unescaped, uErr := url.PathUnescape(href); uErr == nil {
			decodedHref = unescaped
		}
		cleanHref := strings.TrimRight(decodedHref, "/")
		if cleanHref == "" || strings.HasSuffix(cleanHref, collectionPathClean) || strings.HasSuffix(cleanHref, "/trash") {
			continue
		}
		entryID := path.Base(cleanHref)
		if !isValidTrashEntryID(entryID) {
			continue
		}

		var merged ncProp
		for _, ps := range entry.PropStats {
			if strings.Contains(ps.Status, " 200 ") || ps.Status == "" {
				if ps.Prop.ResourceType.Collection != nil {
					merged.ResourceType.Collection = ps.Prop.ResourceType.Collection
				}
				if strings.TrimSpace(ps.Prop.ContentLength) != "" {
					merged.ContentLength = strings.TrimSpace(ps.Prop.ContentLength)
				}
				if strings.TrimSpace(ps.Prop.ContentType) != "" {
					merged.ContentType = strings.TrimSpace(ps.Prop.ContentType)
				}
				if strings.TrimSpace(ps.Prop.OCSize) != "" {
					merged.OCSize = strings.TrimSpace(ps.Prop.OCSize)
				}
				if strings.TrimSpace(ps.Prop.TrashFilename) != "" {
					merged.TrashFilename = strings.TrimSpace(ps.Prop.TrashFilename)
				}
				if strings.TrimSpace(ps.Prop.OriginalLocation) != "" {
					merged.OriginalLocation = strings.TrimSpace(ps.Prop.OriginalLocation)
				}
				if strings.TrimSpace(ps.Prop.DeletionTime) != "" {
					merged.DeletionTime = strings.TrimSpace(ps.Prop.DeletionTime)
				}
			}
		}

		name := merged.TrashFilename
		if name == "" {
			name = entryID
		}
		var sizeVal int64
		if merged.OCSize != "" {
			sizeVal, _ = strconv.ParseInt(merged.OCSize, 10, 64)
		} else if merged.ContentLength != "" {
			sizeVal, _ = strconv.ParseInt(merged.ContentLength, 10, 64)
		}
		trashedTime := ""
		if secs, parseErr := strconv.ParseInt(merged.DeletionTime, 10, 64); parseErr == nil && secs > 0 {
			trashedTime = time.Unix(secs, 0).UTC().Format(time.RFC3339)
		}

		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "webdav",
			ID:                   entryID,
			Name:                 name,
			OriginalPath:         strings.TrimLeft(merged.OriginalLocation, "/"),
			IsDir:                merged.ResourceType.Collection != nil,
			Size:                 sizeVal,
			ModTime:              trashedTime,
			TrashedTime:          trashedTime,
			MimeType:             merged.ContentType,
			CanRestore:           true,
			CanDeletePermanently: true,
		})
	}

	sort.SliceStable(items, func(i, j int) bool {
		if items[i].TrashedTime != items[j].TrashedTime {
			return items[i].TrashedTime > items[j].TrashedTime
		}
		return strings.ToLower(items[i].Name) < strings.ToLower(items[j].Name)
	})

	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
	}, nil
}

func restoreNextcloudTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid nextcloud trash item id %q", itemID)
	}
	trashBase, ok := buildNextcloudTrashBaseURL(mem, remote)
	if !ok {
		return fmt.Errorf("nextcloud trashbin URL could not be resolved")
	}
	srcURL := *trashBase
	srcURL.Path = strings.TrimRight(trashBase.Path, "/") + "/trash/" + url.PathEscape(itemID)
	dstURL := *trashBase
	dstURL.Path = strings.TrimRight(trashBase.Path, "/") + "/restore/" + url.PathEscape(itemID)

	req, err := http.NewRequestWithContext(ctx, "MOVE", srcURL.String(), nil)
	if err != nil {
		return err
	}
	req.Header.Set("Destination", dstURL.String())
	req.Header.Set("Overwrite", "T")
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainHTTPClient(trashRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("nextcloud trash restore failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("nextcloud trash restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func deleteNextcloudTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid nextcloud trash item id %q", itemID)
	}
	trashBase, ok := buildNextcloudTrashBaseURL(mem, remote)
	if !ok {
		return fmt.Errorf("nextcloud trashbin URL could not be resolved")
	}
	targetURL := *trashBase
	targetURL.Path = strings.TrimRight(trashBase.Path, "/") + "/trash/" + url.PathEscape(itemID)

	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, targetURL.String(), nil)
	if err != nil {
		return err
	}
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainHTTPClient(trashRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("nextcloud permanent delete failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("nextcloud permanent delete HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptyNextcloudTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	trashBase, ok := buildNextcloudTrashBaseURL(mem, remote)
	if !ok {
		return fmt.Errorf("nextcloud trashbin URL could not be resolved")
	}
	targetURL := *trashBase
	targetURL.Path = strings.TrimRight(trashBase.Path, "/") + "/trash"

	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, targetURL.String(), nil)
	if err != nil {
		return err
	}
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainHTTPClient(trashRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("nextcloud empty trash failed: %w", err)
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("nextcloud empty trash HTTP %d", resp.StatusCode)
	}
	return nil
}

// --- Dropbox Deleted Files (Trash) ---

func listDropboxTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "dropbox", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("dropbox trash auth error: %w", err)
	}

	type dbxEntry struct {
		Tag         string `json:".tag"`
		Name        string `json:"name"`
		PathLower   string `json:"path_lower"`
		PathDisplay string `json:"path_display"`
	}
	type dbxListResp struct {
		Entries []dbxEntry `json:"entries"`
		Cursor  string     `json:"cursor"`
		HasMore bool       `json:"has_more"`
	}

	const maxDropboxTrashPages = 8
	activePaths := make(map[string]struct{})
	deletedByPath := make(map[string]dbxEntry)
	cursor := ""
	hasMoreAfterScan := false

	for pageNum := 0; pageNum < maxDropboxTrashPages; pageNum++ {
		var (
			rawBody []byte
			status  int
		)
		if pageNum == 0 {
			rawBody, status, err = dropboxPostJSON(
				ctx,
				client,
				strings.TrimRight(dropboxAPIBaseURL, "/")+"/2/files/list_folder",
				map[string]interface{}{
					"path":            "",
					"recursive":       true,
					"include_deleted": true,
					"limit":           200,
				},
			)
		} else {
			rawBody, status, err = dropboxPostJSON(
				ctx,
				client,
				strings.TrimRight(dropboxAPIBaseURL, "/")+"/2/files/list_folder/continue",
				map[string]interface{}{
					"cursor": cursor,
				},
			)
		}
		if err != nil {
			return TrashListResponse{}, fmt.Errorf("dropbox trash list failed: %w", err)
		}
		if status < 200 || status >= 300 {
			return TrashListResponse{}, fmt.Errorf("dropbox trash list HTTP %d", status)
		}

		var page dbxListResp
		if err := json.Unmarshal(rawBody, &page); err != nil {
			return TrashListResponse{}, fmt.Errorf("dropbox trash parse error: %w", err)
		}
		for _, e := range page.Entries {
			key := strings.ToLower(strings.TrimSpace(e.PathLower))
			if key == "" {
				key = strings.ToLower(strings.TrimSpace(e.PathDisplay))
			}
			if key == "" {
				continue
			}
			if e.Tag == "deleted" {
				delete(activePaths, key)
				deletedByPath[key] = e
			} else {
				activePaths[key] = struct{}{}
				delete(deletedByPath, key)
			}
		}

		if !page.HasMore || strings.TrimSpace(page.Cursor) == "" || len(deletedByPath) >= trashMaxItems {
			hasMoreAfterScan = page.HasMore
			break
		}
		hasMoreAfterScan = page.HasMore
		cursor = page.Cursor
	}

	items := make([]TrashItem, 0, len(deletedByPath))
	for key, e := range deletedByPath {
		if _, isActive := activePaths[key]; isActive {
			continue
		}
		if len(items) >= trashMaxItems {
			break
		}
		displayPath := strings.TrimSpace(e.PathDisplay)
		if displayPath == "" {
			displayPath = strings.TrimSpace(e.PathLower)
		}
		name := strings.TrimSpace(e.Name)
		if name == "" {
			name = path.Base(displayPath)
		}
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "dropbox",
			ID:                   displayPath,
			Name:                 name,
			OriginalPath:         strings.TrimLeft(displayPath, "/"),
			IsDir:                false,
			Size:                 0,
			CanRestore:           true,
			CanDeletePermanently: false,
		})
	}

	sort.SliceStable(items, func(i, j int) bool {
		return strings.ToLower(items[i].Name) < strings.ToLower(items[j].Name)
	})

	warning := ""
	if hasMoreAfterScan {
		warning = "Dropbox Trash scan reached its page limit; some older deleted files may not be shown."
	}

	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: false,
		Warning:            warning,
	}, nil
}

func restoreDropboxTrashItem(ctx context.Context, mem *MemoryStorage, remote, rawPath string) error {
	cleanPath := strings.TrimSpace(rawPath)
	if cleanPath == "" || containsDotDotSegment(cleanPath) || strings.ContainsAny(cleanPath, "\r\n\x00") {
		return fmt.Errorf("invalid dropbox path %q", rawPath)
	}
	if !strings.HasPrefix(cleanPath, "/") {
		cleanPath = "/" + cleanPath
	}

	client, err := buildOAuthRemoteClient(ctx, remote, mem, "dropbox", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("dropbox restore auth error: %w", err)
	}

	revBody, status, err := dropboxPostJSON(
		ctx,
		client,
		strings.TrimRight(dropboxAPIBaseURL, "/")+"/2/files/list_revisions",
		map[string]interface{}{
			"path":  cleanPath,
			"mode":  "path",
			"limit": 1,
		},
	)
	if err != nil {
		return fmt.Errorf("dropbox list_revisions failed: %w", err)
	}
	if status < 200 || status >= 300 {
		return fmt.Errorf("dropbox list_revisions HTTP %d", status)
	}

	var revResp struct {
		Entries []struct {
			Rev string `json:"rev"`
		} `json:"entries"`
	}
	if err := json.Unmarshal(revBody, &revResp); err != nil {
		return fmt.Errorf("dropbox list_revisions parse error: %w", err)
	}
	if len(revResp.Entries) == 0 || strings.TrimSpace(revResp.Entries[0].Rev) == "" {
		return fmt.Errorf("no restorable revision found for %q (Dropbox API only restores files with revisions)", cleanPath)
	}

	_, restoreStatus, err := dropboxPostJSON(
		ctx,
		client,
		strings.TrimRight(dropboxAPIBaseURL, "/")+"/2/files/restore",
		map[string]interface{}{
			"path": cleanPath,
			"rev":  strings.TrimSpace(revResp.Entries[0].Rev),
		},
	)
	if err != nil {
		return fmt.Errorf("dropbox restore failed: %w", err)
	}
	if restoreStatus < 200 || restoreStatus >= 300 {
		return fmt.Errorf("dropbox restore HTTP %d", restoreStatus)
	}
	return nil
}
