package main

import (
	"bytes"
	"context"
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
}

func stripTrashRemotePrefix(remote string) string {
	trimmed := strings.TrimSpace(remote)
	if strings.HasPrefix(trimmed, trashRemotePrefix) {
		return strings.TrimSpace(strings.TrimPrefix(trimmed, trashRemotePrefix))
	}
	return trimmed
}

func remoteSupportsTrash(mem *MemoryStorage, remoteName, remoteType string) bool {
	switch strings.ToLower(strings.TrimSpace(remoteType)) {
	case "drive", "dropbox":
		return true
	case "webdav":
		return mem != nil && isNextcloudOrOwnCloud(mem, remoteName)
	default:
		return false
	}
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
	case "dropbox":
		res, err = listDropboxTrashItems(ctx, mem, baseRemote)
	case "webdav":
		res, err = listNextcloudTrashItems(ctx, mem, baseRemote)
	default:
		res = TrashListResponse{Items: []TrashItem{}}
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
	case "dropbox":
		targetPath := trimmedOrig
		if targetPath == "" {
			targetPath = trimmedID
		}
		err = restoreDropboxTrashItem(ctx, mem, baseRemote, targetPath)
	case "webdav":
		err = restoreNextcloudTrashItem(ctx, mem, baseRemote, trimmedID)
	default:
		err = fmt.Errorf("trash restore not supported for type %q", remoteType)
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
	case "webdav":
		err = deleteNextcloudTrashItem(ctx, mem, baseRemote, trimmedID)
	case "dropbox":
		err = fmt.Errorf("permanent deletion of individual deleted files is not supported by the Dropbox API")
	default:
		err = fmt.Errorf("permanent trash deletion not supported for type %q", remoteType)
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
	case "webdav":
		err = emptyNextcloudTrash(ctx, mem, baseRemote)
	case "dropbox":
		err = fmt.Errorf("emptying trash is not supported by the Dropbox API")
	default:
		err = fmt.Errorf("empty trash not supported for type %q", remoteType)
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
