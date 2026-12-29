package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"path"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/operations"
	"github.com/t3rm1n4l/go-mega"
)

var pikpakAPIBaseURL = "https://api-drive.mypikpak.com"

// --- MEGA Trash ---

func listMegaTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return TrashListResponse{}, err
	}
	trashNode := m.FS.GetTrash()
	if trashNode == nil {
		return TrashListResponse{Items: []TrashItem{}, SupportsEmptyTrash: true}, nil
	}
	children, err := m.FS.GetChildren(trashNode)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("mega trash list failed: %w", err)
	}
	items := make([]TrashItem, 0, len(children))
	for _, n := range children {
		if len(items) >= trashMaxItems {
			break
		}
		if n == nil {
			continue
		}
		isDir := n.GetType() == mega.FOLDER
		modTime := ""
		if !n.GetTimeStamp().IsZero() {
			modTime = n.GetTimeStamp().UTC().Format(time.RFC3339)
		}
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "mega",
			ID:                   n.GetHash(),
			Name:                 n.GetName(),
			IsDir:                isDir,
			Size:                 n.GetSize(),
			ModTime:              modTime,
			TrashedTime:          modTime,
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

func restoreMegaTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid MEGA trash item ID")
	}
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return err
	}
	node := m.FS.HashLookup(itemID)
	if node == nil {
		return fmt.Errorf("MEGA trash item %q not found", itemID)
	}
	root := m.FS.GetRoot()
	if root == nil {
		return fmt.Errorf("MEGA root node unavailable")
	}
	if err := m.Move(node, root); err != nil {
		return fmt.Errorf("MEGA trash restore failed: %w", err)
	}
	return nil
}

func deleteMegaTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid MEGA trash item ID")
	}
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return err
	}
	node := m.FS.HashLookup(itemID)
	if node == nil {
		return fmt.Errorf("MEGA trash item %q not found", itemID)
	}
	if err := m.Delete(node, true); err != nil {
		return fmt.Errorf("MEGA permanent delete failed: %w", err)
	}
	return nil
}

func emptyMegaTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return err
	}
	trashNode := m.FS.GetTrash()
	if trashNode == nil {
		return nil
	}
	children, err := m.FS.GetChildren(trashNode)
	if err != nil {
		return fmt.Errorf("MEGA trash list failed: %w", err)
	}
	var firstErr error
	for _, n := range children {
		if n == nil {
			continue
		}
		if delErr := m.Delete(n, true); delErr != nil && firstErr == nil {
			firstErr = delErr
		}
	}
	return firstErr
}

// --- pCloud Trash ---

type pcloudAPIError struct {
	Result int    `json:"result"`
	Error  string `json:"error"`
}

type pcloudTrashItem struct {
	FileID      int64  `json:"fileid"`
	FolderID    int64  `json:"folderid"`
	Name        string `json:"name"`
	Size        int64  `json:"size"`
	IsFolder    bool   `json:"isfolder"`
	ContentType string `json:"contenttype"`
	Modified    string `json:"modified"`
	Deleted     string `json:"deleted"`
	Path        string `json:"path"`
}

func parsePCloudTime(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ""
	}
	layouts := []string{
		time.RFC1123Z,
		time.RFC1123,
		"Mon, 02 Jan 2006 15:04:05 -0700",
		time.RFC3339,
	}
	for _, layout := range layouts {
		if t, err := time.Parse(layout, trimmed); err == nil {
			return t.UTC().Format(time.RFC3339)
		}
	}
	return ""
}

func parsePCloudTrashID(itemID string) (paramName string, numericID string, err error) {
	trimmed := strings.TrimSpace(itemID)
	if strings.HasPrefix(trimmed, "f:") {
		id := strings.TrimPrefix(trimmed, "f:")
		if _, parseErr := strconv.ParseInt(id, 10, 64); parseErr != nil {
			return "", "", fmt.Errorf("invalid pCloud file trash ID")
		}
		return "fileid", id, nil
	}
	if strings.HasPrefix(trimmed, "d:") {
		id := strings.TrimPrefix(trimmed, "d:")
		if _, parseErr := strconv.ParseInt(id, 10, 64); parseErr != nil {
			return "", "", fmt.Errorf("invalid pCloud folder trash ID")
		}
		return "folderid", id, nil
	}
	return "", "", fmt.Errorf("invalid pCloud trash ID %q", itemID)
}

func doPCloudGetJSON(ctx context.Context, client *http.Client, mem *MemoryStorage, remote, apiPath string, query url.Values) ([]byte, error) {
	base := resolvePCloudAPIBase(mem, remote)
	endpoint := base + apiPath
	if len(query) > 0 {
		endpoint += "?" + query.Encode()
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
	if err != nil {
		return nil, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("pCloud %s HTTP %d", apiPath, resp.StatusCode)
	}
	var apiErr pcloudAPIError
	if err := json.Unmarshal(body, &apiErr); err == nil && apiErr.Result != 0 {
		return nil, fmt.Errorf("pCloud %s error %d: %s", apiPath, apiErr.Result, apiErr.Error)
	}
	return body, nil
}

func listPCloudTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("pcloud trash auth error: %w", err)
	}
	body, err := doPCloudGetJSON(ctx, client, mem, remote, "/trash_list", url.Values{"folderid": {"0"}})
	if err != nil {
		return TrashListResponse{}, err
	}
	var parsed struct {
		Metadata struct {
			Contents []pcloudTrashItem `json:"contents"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return TrashListResponse{}, fmt.Errorf("pcloud trash parse error: %w", err)
	}
	items := make([]TrashItem, 0, len(parsed.Metadata.Contents))
	for _, entry := range parsed.Metadata.Contents {
		if len(items) >= trashMaxItems {
			break
		}
		id := fmt.Sprintf("f:%d", entry.FileID)
		if entry.IsFolder {
			id = fmt.Sprintf("d:%d", entry.FolderID)
		}
		trashedTime := parsePCloudTime(entry.Deleted)
		modTime := parsePCloudTime(entry.Modified)
		if trashedTime == "" {
			trashedTime = modTime
		}
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           "pcloud",
			ID:                   id,
			Name:                 entry.Name,
			OriginalPath:         strings.TrimLeft(entry.Path, "/"),
			IsDir:                entry.IsFolder,
			Size:                 entry.Size,
			ModTime:              modTime,
			TrashedTime:          trashedTime,
			MimeType:             entry.ContentType,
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
		WebTrashURL:        "https://my.pcloud.com/#/filemanager?folder=0&trash=1",
	}, nil
}

func restorePCloudTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	param, id, err := parsePCloudTrashID(itemID)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("pcloud trash auth error: %w", err)
	}
	_, err = doPCloudGetJSON(ctx, client, mem, remote, "/trash_restore", url.Values{param: {id}})
	return err
}

func deletePCloudTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	param, id, err := parsePCloudTrashID(itemID)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("pcloud trash auth error: %w", err)
	}
	_, err = doPCloudGetJSON(ctx, client, mem, remote, "/trash_clear", url.Values{param: {id}})
	return err
}

func emptyPCloudTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("pcloud trash auth error: %w", err)
	}
	_, err = doPCloudGetJSON(ctx, client, mem, remote, "/trash_clear", url.Values{"folderid": {"0"}})
	return err
}

// --- Box Trash ---

func parseBoxTrashID(itemID string) (kind string, id string, err error) {
	trimmed := strings.TrimSpace(itemID)
	if strings.HasPrefix(trimmed, "file:") {
		id = strings.TrimPrefix(trimmed, "file:")
		kind = "files"
	} else if strings.HasPrefix(trimmed, "folder:") {
		id = strings.TrimPrefix(trimmed, "folder:")
		kind = "folders"
	} else {
		return "", "", fmt.Errorf("invalid Box trash item ID %q", itemID)
	}
	if !isValidTrashEntryID(id) {
		return "", "", fmt.Errorf("invalid Box trash item ID %q", itemID)
	}
	return kind, id, nil
}

func listBoxTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "box", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("box trash auth error: %w", err)
	}
	base := strings.TrimRight(boxAPIBaseURL, "/")
	items := make([]TrashItem, 0)
	offset := 0
	const pageSize = 100

	for page := 0; page < 5 && len(items) < trashMaxItems; page++ {
		q := url.Values{}
		q.Set("fields", "type,id,name,size,modified_at,trashed_at,path_collection")
		q.Set("limit", strconv.Itoa(pageSize))
		q.Set("offset", strconv.Itoa(offset))

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, base+"/folders/trash/items?"+q.Encode(), nil)
		if err != nil {
			return TrashListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return TrashListResponse{}, fmt.Errorf("box trash list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil {
			return TrashListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return TrashListResponse{}, fmt.Errorf("box trash list HTTP %d", resp.StatusCode)
		}

		var parsed struct {
			TotalCount int `json:"total_count"`
			Entries    []struct {
				Type           string `json:"type"`
				ID             string `json:"id"`
				Name           string `json:"name"`
				Size           int64  `json:"size"`
				ModifiedAt     string `json:"modified_at"`
				TrashedAt      string `json:"trashed_at"`
				PathCollection struct {
					Entries []struct {
						ID   string `json:"id"`
						Name string `json:"name"`
					} `json:"entries"`
				} `json:"path_collection"`
			} `json:"entries"`
		}
		if err := json.Unmarshal(body, &parsed); err != nil {
			return TrashListResponse{}, fmt.Errorf("box trash parse error: %w", err)
		}

		for _, e := range parsed.Entries {
			if len(items) >= trashMaxItems {
				break
			}
			isDir := strings.EqualFold(e.Type, "folder")
			idPrefix := "file:"
			if isDir {
				idPrefix = "folder:"
			}
			origParts := make([]string, 0, len(e.PathCollection.Entries)+1)
			for _, p := range e.PathCollection.Entries {
				if p.ID != "0" && strings.TrimSpace(p.Name) != "" {
					origParts = append(origParts, p.Name)
				}
			}
			origParts = append(origParts, e.Name)

			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           "box",
				ID:                   idPrefix + e.ID,
				Name:                 e.Name,
				OriginalPath:         strings.Join(origParts, "/"),
				IsDir:                isDir,
				Size:                 e.Size,
				ModTime:              e.ModifiedAt,
				TrashedTime:          e.TrashedAt,
				CanRestore:           true,
				CanDeletePermanently: true,
			})
		}

		offset += len(parsed.Entries)
		if len(parsed.Entries) == 0 || offset >= parsed.TotalCount {
			break
		}
	}

	sort.Slice(items, func(i, j int) bool {
		return items[i].TrashedTime > items[j].TrashedTime
	})
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
		WebTrashURL:        "https://app.box.com/trash",
	}, nil
}

func restoreBoxTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	kind, id, err := parseBoxTrashID(itemID)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "box", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("box trash auth error: %w", err)
	}
	endpoint := strings.TrimRight(boxAPIBaseURL, "/") + "/" + kind + "/" + url.PathEscape(id)

	postRestore := func(payload string) (int, error) {
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, strings.NewReader(payload))
		if err != nil {
			return 0, err
		}
		req.Header.Set("Content-Type", "application/json")
		resp, err := client.Do(req)
		if err != nil {
			return 0, err
		}
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		resp.Body.Close()
		return resp.StatusCode, nil
	}

	status, err := postRestore("{}")
	if err != nil {
		return fmt.Errorf("box trash restore failed: %w", err)
	}
	if status == http.StatusConflict {
		// Original parent folder may have been deleted; restore to root ("0").
		status, err = postRestore(`{"parent":{"id":"0"}}`)
		if err != nil {
			return fmt.Errorf("box trash restore to root failed: %w", err)
		}
	}
	if status < 200 || status >= 300 {
		return fmt.Errorf("box trash restore HTTP %d", status)
	}
	return nil
}

func deleteBoxTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	kind, id, err := parseBoxTrashID(itemID)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "box", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("box trash auth error: %w", err)
	}
	endpoint := strings.TrimRight(boxAPIBaseURL, "/") + "/" + kind + "/" + url.PathEscape(id) + "/trash"
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("box permanent delete failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("box permanent delete HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptyBoxTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	list, err := listBoxTrashItems(ctx, mem, remote)
	if err != nil {
		return err
	}
	var firstErr error
	for _, item := range list.Items {
		if delErr := deleteBoxTrashItem(ctx, mem, remote, item.ID); delErr != nil && firstErr == nil {
			firstErr = delErr
		}
	}
	return firstErr
}

// --- Yandex Disk Trash ---

func listYandexTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "yandex", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("yandex trash auth error: %w", err)
	}
	base := strings.TrimRight(yandexAPIBaseURL, "/")
	items := make([]TrashItem, 0)
	offset := 0
	const pageSize = 100

	for page := 0; page < 5 && len(items) < trashMaxItems; page++ {
		q := url.Values{}
		q.Set("path", "/")
		q.Set("limit", strconv.Itoa(pageSize))
		q.Set("offset", strconv.Itoa(offset))

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, base+"/trash/resources?"+q.Encode(), nil)
		if err != nil {
			return TrashListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return TrashListResponse{}, fmt.Errorf("yandex trash list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil {
			return TrashListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return TrashListResponse{}, fmt.Errorf("yandex trash list HTTP %d", resp.StatusCode)
		}

		var parsed struct {
			Embedded struct {
				Total int `json:"total"`
				Items []struct {
					Name       string `json:"name"`
					Path       string `json:"path"`
					OriginPath string `json:"origin_path"`
					Type       string `json:"type"`
					Size       int64  `json:"size"`
					MimeType   string `json:"mime_type"`
					Modified   string `json:"modified"`
					Deleted    string `json:"deleted"`
				} `json:"items"`
			} `json:"_embedded"`
		}
		if err := json.Unmarshal(body, &parsed); err != nil {
			return TrashListResponse{}, fmt.Errorf("yandex trash parse error: %w", err)
		}

		for _, e := range parsed.Embedded.Items {
			if len(items) >= trashMaxItems {
				break
			}
			trashed := e.Deleted
			if trashed == "" {
				trashed = e.Modified
			}
			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           "yandex",
				ID:                   e.Path,
				Name:                 e.Name,
				OriginalPath:         strings.TrimPrefix(e.OriginPath, "disk:/"),
				IsDir:                strings.EqualFold(e.Type, "dir"),
				Size:                 e.Size,
				ModTime:              e.Modified,
				TrashedTime:          trashed,
				MimeType:             e.MimeType,
				CanRestore:           true,
				CanDeletePermanently: true,
			})
		}

		offset += len(parsed.Embedded.Items)
		if len(parsed.Embedded.Items) == 0 || offset >= parsed.Embedded.Total {
			break
		}
	}

	sort.Slice(items, func(i, j int) bool {
		return items[i].TrashedTime > items[j].TrashedTime
	})
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
		WebTrashURL:        "https://disk.yandex.com/client/trash",
	}, nil
}

func restoreYandexTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isSafeTrashIdentifier(itemID) {
		return fmt.Errorf("invalid Yandex trash item path")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "yandex", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("yandex trash auth error: %w", err)
	}
	q := url.Values{}
	q.Set("path", itemID)
	endpoint := strings.TrimRight(yandexAPIBaseURL, "/") + "/trash/resources/restore?" + q.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodPut, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("yandex trash restore failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated &&
		resp.StatusCode != http.StatusAccepted && resp.StatusCode != http.StatusNoContent {
		return fmt.Errorf("yandex trash restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func deleteYandexTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isSafeTrashIdentifier(itemID) {
		return fmt.Errorf("invalid Yandex trash item path")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "yandex", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("yandex trash auth error: %w", err)
	}
	q := url.Values{}
	q.Set("path", itemID)
	endpoint := strings.TrimRight(yandexAPIBaseURL, "/") + "/trash/resources?" + q.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("yandex trash delete failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated &&
		resp.StatusCode != http.StatusAccepted && resp.StatusCode != http.StatusNoContent {
		return fmt.Errorf("yandex trash delete HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptyYandexTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "yandex", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("yandex trash auth error: %w", err)
	}
	endpoint := strings.TrimRight(yandexAPIBaseURL, "/") + "/trash/resources"
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("yandex empty trash failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated &&
		resp.StatusCode != http.StatusAccepted && resp.StatusCode != http.StatusNoContent {
		return fmt.Errorf("yandex empty trash HTTP %d", resp.StatusCode)
	}
	return nil
}

// --- Infomaniak kDrive Trash ---

func getKDriveID(mem *MemoryStorage, remote string) (string, error) {
	if mem == nil {
		return "", fmt.Errorf("kDrive remote %q not found", remote)
	}
	id, _ := mem.GetValue(remote, "drive_id")
	id = strings.TrimSpace(id)
	if id == "" || !isValidTrashEntryID(id) {
		return "", fmt.Errorf("kDrive remote %q is missing drive_id", remote)
	}
	return id, nil
}

func listKDriveTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return TrashListResponse{}, err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", trashRequestTimeout)
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("kdrive trash auth error: %w", err)
	}
	base := resolveKDriveAPIBase(mem, remote)
	items := make([]TrashItem, 0)
	var cursor string

	for page := 0; page < 5 && len(items) < trashMaxItems; page++ {
		q := url.Values{}
		q.Set("per_page", "100")
		if cursor != "" {
			q.Set("cursor", cursor)
		}
		endpoint := fmt.Sprintf("%s/3/drive/%s/trash?%s", base, url.PathEscape(driveID), q.Encode())
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return TrashListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return TrashListResponse{}, fmt.Errorf("kdrive trash list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil {
			return TrashListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return TrashListResponse{}, fmt.Errorf("kdrive trash list HTTP %d", resp.StatusCode)
		}
		var parsed struct {
			Data []struct {
				ID           json.RawMessage `json:"id"`
				Name         string          `json:"name"`
				Type         string          `json:"type"`
				Size         int64           `json:"size"`
				MimeType     string          `json:"mime_type"`
				Path         string          `json:"path"`
				LastModified int64           `json:"last_modified_at"`
				DeletedAt    int64           `json:"deleted_at"`
			} `json:"data"`
			HasMore bool   `json:"has_more"`
			Cursor  string `json:"cursor"`
		}
		if err := json.Unmarshal(body, &parsed); err != nil {
			return TrashListResponse{}, fmt.Errorf("kdrive trash parse error: %w", err)
		}
		for _, e := range parsed.Data {
			if len(items) >= trashMaxItems {
				break
			}
			idStr := strings.Trim(string(e.ID), `" `)
			if idStr == "" {
				continue
			}
			modTime := ""
			if e.LastModified > 0 {
				modTime = time.Unix(e.LastModified, 0).UTC().Format(time.RFC3339)
			}
			trashedTime := ""
			if e.DeletedAt > 0 {
				trashedTime = time.Unix(e.DeletedAt, 0).UTC().Format(time.RFC3339)
			} else {
				trashedTime = modTime
			}
			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           "kdrive",
				ID:                   idStr,
				Name:                 e.Name,
				OriginalPath:         strings.TrimLeft(e.Path, "/"),
				IsDir:                strings.EqualFold(e.Type, "dir"),
				Size:                 e.Size,
				ModTime:              modTime,
				TrashedTime:          trashedTime,
				MimeType:             e.MimeType,
				CanRestore:           true,
				CanDeletePermanently: true,
			})
		}
		if !parsed.HasMore || parsed.Cursor == "" {
			break
		}
		cursor = parsed.Cursor
	}
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
		WebTrashURL:        fmt.Sprintf("https://kdrive.infomaniak.com/app/drive/%s/trash", url.PathEscape(driveID)),
	}, nil
}

func restoreKDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid kDrive trash item ID")
	}
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("kdrive trash auth error: %w", err)
	}
	endpoint := fmt.Sprintf("%s/2/drive/%s/trash/%s/restore", resolveKDriveAPIBase(mem, remote), url.PathEscape(driveID), url.PathEscape(itemID))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader([]byte("{}")))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("kdrive trash restore failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("kdrive trash restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func deleteKDriveTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid kDrive trash item ID")
	}
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("kdrive trash auth error: %w", err)
	}
	endpoint := fmt.Sprintf("%s/2/drive/%s/trash/%s", resolveKDriveAPIBase(mem, remote), url.PathEscape(driveID), url.PathEscape(itemID))
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("kdrive permanent delete failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("kdrive permanent delete HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptyKDriveTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", trashRequestTimeout)
	if err != nil {
		return fmt.Errorf("kdrive trash auth error: %w", err)
	}
	endpoint := fmt.Sprintf("%s/2/drive/%s/trash", resolveKDriveAPIBase(mem, remote), url.PathEscape(driveID))
	req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("kdrive empty trash failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("kdrive empty trash HTTP %d", resp.StatusCode)
	}
	return nil
}

// --- Seafile Trash ---

type seafileRepoEntry struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Encrypted bool   `json:"encrypted"`
	Type      string `json:"type"`
}

func listSeafileRepoIDs(ctx context.Context, mem *MemoryStorage, remote, baseURL, token string, client *http.Client) ([]seafileRepoEntry, error) {
	if configured, ok := mem.GetValue(remote, "library"); ok && strings.TrimSpace(configured) != "" {
		cfg := strings.TrimSpace(configured)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/api2/repos/", nil)
		if err == nil {
			req.Header.Set("Authorization", "Token "+token)
			if resp, doErr := client.Do(req); doErr == nil {
				body, _ := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
				resp.Body.Close()
				if resp.StatusCode >= 200 && resp.StatusCode < 300 {
					var repos []seafileRepoEntry
					if json.Unmarshal(body, &repos) == nil {
						for _, r := range repos {
							if r.ID == cfg || strings.EqualFold(r.Name, cfg) {
								return []seafileRepoEntry{r}, nil
							}
						}
					}
				}
			}
		}
		return []seafileRepoEntry{{ID: cfg, Name: cfg}}, nil
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/api2/repos/", nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Token "+token)
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("seafile repos list failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
	resp.Body.Close()
	if readErr != nil {
		return nil, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("seafile repos list HTTP %d", resp.StatusCode)
	}
	var repos []seafileRepoEntry
	if err := json.Unmarshal(body, &repos); err != nil {
		return nil, fmt.Errorf("seafile repos parse error: %w", err)
	}
	out := make([]seafileRepoEntry, 0, len(repos))
	for _, r := range repos {
		if !r.Encrypted && r.ID != "" {
			out = append(out, r)
		}
	}
	return out, nil
}

func listSeafileTrashItems(ctx context.Context, mem *MemoryStorage, remote string) (TrashListResponse, error) {
	baseURL, token, client, err := getSeafileAuth(ctx, mem, remote)
	if err != nil {
		return TrashListResponse{}, err
	}
	repos, err := listSeafileRepoIDs(ctx, mem, remote, baseURL, token, client)
	if err != nil {
		return TrashListResponse{}, err
	}
	items := make([]TrashItem, 0)
	for _, repo := range repos {
		if len(items) >= trashMaxItems {
			break
		}
		endpoint := fmt.Sprintf("%s/api/v2.1/repos/%s/trash/?path=/&per_page=100", baseURL, url.PathEscape(repo.ID))
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			continue
		}
		req.Header.Set("Authorization", "Token "+token)
		resp, err := client.Do(req)
		if err != nil {
			continue
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, trashMaxMetadataPayload))
		resp.Body.Close()
		if readErr != nil || resp.StatusCode < 200 || resp.StatusCode >= 300 {
			continue
		}
		var parsed struct {
			Data []struct {
				CommitID    string `json:"commit_id"`
				ObjName     string `json:"obj_name"`
				ParentDir   string `json:"parent_dir"`
				IsDir       bool   `json:"is_dir"`
				Size        int64  `json:"size"`
				DeletedTime string `json:"deleted_time"`
				Time        string `json:"time"`
				Description string `json:"description"`
			} `json:"data"`
		}
		if json.Unmarshal(body, &parsed) != nil {
			continue
		}
		for _, e := range parsed.Data {
			if len(items) >= trashMaxItems {
				break
			}
			name := strings.TrimSpace(e.ObjName)
			if name == "" {
				name = strings.TrimSpace(e.Description)
			}
			if name == "" {
				name = e.CommitID
			}
			parent := e.ParentDir
			if parent == "" {
				parent = "/"
			}
			trashed := e.DeletedTime
			if trashed == "" {
				trashed = e.Time
			}
			origPath := path.Join(repo.Name, strings.TrimPrefix(parent, "/"), name)
			seafileRef, _ := json.Marshal(seafileTrashRef{
				RepoID:    repo.ID,
				CommitID:  e.CommitID,
				ParentDir: parent,
				ObjName:   e.ObjName,
				IsDir:     e.IsDir,
			})
			itemID := seafileTrashIDPrefix + base64.RawURLEncoding.EncodeToString(seafileRef)
			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           "seafile",
				ID:                   itemID,
				Name:                 name,
				OriginalPath:         strings.TrimLeft(origPath, "/"),
				IsDir:                e.IsDir,
				Size:                 e.Size,
				TrashedTime:          trashed,
				CanRestore:           e.CommitID != "",
				CanDeletePermanently: false,
			})
		}
	}
	sort.Slice(items, func(i, j int) bool {
		return items[i].TrashedTime > items[j].TrashedTime
	})
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: len(repos) > 0,
		WebTrashURL:        baseURL,
	}, nil
}

const seafileTrashIDPrefix = "uc_seafile:"
const pikpakTrashIDPrefix = "uc_pikpak:"

type seafileTrashRef struct {
	RepoID    string `json:"repo_id"`
	CommitID  string `json:"commit_id"`
	ParentDir string `json:"parent_dir"`
	ObjName   string `json:"obj_name"`
	IsDir     bool   `json:"is_dir"`
}

type pikpakTrashRef struct {
	ID   string `json:"id"`
	Path string `json:"path"`
}

func decodeSeafileTrashRef(itemID string) (seafileTrashRef, error) {
	if strings.HasPrefix(itemID, seafileTrashIDPrefix) {
		raw, err := base64.RawURLEncoding.DecodeString(strings.TrimPrefix(itemID, seafileTrashIDPrefix))
		if err != nil {
			return seafileTrashRef{}, fmt.Errorf("invalid Seafile trash item ID encoding")
		}
		var ref seafileTrashRef
		if err := json.Unmarshal(raw, &ref); err != nil {
			return seafileTrashRef{}, fmt.Errorf("invalid Seafile trash item ID payload")
		}
		return ref, nil
	}
	if !isSafeTrashIdentifier(itemID) {
		return seafileTrashRef{}, fmt.Errorf("invalid Seafile trash item ID")
	}
	parts := strings.SplitN(itemID, "|", 5)
	if len(parts) < 5 {
		return seafileTrashRef{}, fmt.Errorf("invalid Seafile trash item ID format")
	}
	return seafileTrashRef{
		RepoID:    parts[0],
		CommitID:  parts[1],
		ParentDir: parts[2],
		ObjName:   parts[3],
		IsDir:     parts[4] == "1",
	}, nil
}

func decodePikPakTrashRef(itemID string) pikpakTrashRef {
	if strings.HasPrefix(itemID, pikpakTrashIDPrefix) {
		if raw, err := base64.RawURLEncoding.DecodeString(strings.TrimPrefix(itemID, pikpakTrashIDPrefix)); err == nil {
			var ref pikpakTrashRef
			if json.Unmarshal(raw, &ref) == nil {
				return ref
			}
		}
	}
	return pikpakTrashRef{ID: itemID, Path: itemID}
}

func restoreSeafileTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	ref, err := decodeSeafileTrashRef(itemID)
	if err != nil {
		return err
	}
	repoID, commitID, parentDir, objName := ref.RepoID, ref.CommitID, ref.ParentDir, ref.ObjName
	if !isValidCloudResourceID(repoID) || commitID == "" {
		return fmt.Errorf("Seafile trash item missing or invalid repo/commit ID")
	}
	baseURL, token, client, err := getSeafileAuth(ctx, mem, remote)
	if err != nil {
		return err
	}
	targetPath := path.Join("/", parentDir, objName)
	endpoint := fmt.Sprintf("%s/api2/repos/%s/file/revert/", baseURL, url.PathEscape(repoID))
	if ref.IsDir {
		endpoint = fmt.Sprintf("%s/api/v2.1/repos/%s/dir/revert/", baseURL, url.PathEscape(repoID))
	}
	form := url.Values{}
	form.Set("p", targetPath)
	form.Set("commit_id", commitID)
	req, err := http.NewRequestWithContext(ctx, http.MethodPut, endpoint, strings.NewReader(form.Encode()))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Token "+token)
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("seafile trash restore failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("seafile trash restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func emptySeafileTrash(ctx context.Context, mem *MemoryStorage, remote string) error {
	baseURL, token, client, err := getSeafileAuth(ctx, mem, remote)
	if err != nil {
		return err
	}
	repos, err := listSeafileRepoIDs(ctx, mem, remote, baseURL, token, client)
	if err != nil {
		return err
	}
	var firstErr error
	for _, repo := range repos {
		if !isValidCloudResourceID(repo.ID) {
			continue
		}
		endpoint := fmt.Sprintf("%s/api/v2.1/repos/%s/trash/", baseURL, url.PathEscape(repo.ID))
		req, err := http.NewRequestWithContext(ctx, http.MethodDelete, endpoint, nil)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		req.Header.Set("Authorization", "Token "+token)
		resp, err := client.Do(req)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		resp.Body.Close()
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			if firstErr == nil {
				firstErr = fmt.Errorf("seafile empty trash HTTP %d", resp.StatusCode)
			}
		}
	}
	return firstErr
}

// --- PikPak & Jottacloud (rclone trashed_only + CleanUp) ---

var errTrashLimitReached = errors.New("trash item limit reached")

func listRcloneTrashedOnly(ctx context.Context, remote, remoteType string, canRestore, canDelete bool, webTrashURL string) (TrashListResponse, error) {
	f, err := fs.NewFs(ctx, remote+",trashed_only=true:")
	if err != nil {
		return TrashListResponse{}, fmt.Errorf("%s trash open failed: %w", remoteType, err)
	}
	items := make([]TrashItem, 0)
	opt := &operations.ListJSONOpt{Recurse: true, NoMimeType: false}
	err = operations.ListJSON(ctx, f, "", opt, func(item *operations.ListJSONItem) error {
		if len(items) >= trashMaxItems {
			return errTrashLimitReached
		}
		modTime := ""
		if !item.ModTime.When.IsZero() {
			modTime = item.ModTime.When.UTC().Format(time.RFC3339)
		}
		id := item.ID
		if id == "" {
			id = item.Path
		}
		if remoteType == "pikpak" {
			refBytes, _ := json.Marshal(pikpakTrashRef{
				ID:   id,
				Path: item.Path,
			})
			id = pikpakTrashIDPrefix + base64.RawURLEncoding.EncodeToString(refBytes)
		}
		items = append(items, TrashItem{
			Remote:               remote,
			RemoteType:           remoteType,
			ID:                   id,
			Name:                 item.Name,
			OriginalPath:         item.Path,
			IsDir:                item.IsDir,
			Size:                 item.Size,
			ModTime:              modTime,
			TrashedTime:          modTime,
			MimeType:             item.MimeType,
			CanRestore:           canRestore && id != "",
			CanDeletePermanently: canDelete && item.Path != "",
		})
		return nil
	})
	if err != nil && !errors.Is(err, errTrashLimitReached) {
		return TrashListResponse{}, fmt.Errorf("%s trash list failed: %w", remoteType, err)
	}
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: f.Features().CleanUp != nil,
		WebTrashURL:        webTrashURL,
	}, nil
}

func listPikPakTrashItems(ctx context.Context, remote string) (TrashListResponse, error) {
	return listRcloneTrashedOnly(ctx, remote, "pikpak", true, true, "https://mypikpak.com/drive/trash")
}

func restorePikPakTrashItem(ctx context.Context, mem *MemoryStorage, remote, itemID string) error {
	ref := decodePikPakTrashRef(itemID)
	rawID := strings.TrimSpace(ref.ID)
	if !isSafeTrashIdentifier(rawID) {
		return fmt.Errorf("invalid PikPak trash item ID")
	}
	if mem == nil {
		return fmt.Errorf("remote %q not found", remote)
	}
	// Open the remote briefly to ensure rclone has refreshed the OAuth token if expired.
	if _, err := fs.NewFs(ctx, remote+",trashed_only=true:"); err != nil {
		return fmt.Errorf("pikpak auth refresh failed: %w", err)
	}
	rawToken, _ := mem.GetValue(remote, "token")
	var tok struct {
		AccessToken string `json:"access_token"`
	}
	if err := json.Unmarshal([]byte(rawToken), &tok); err != nil || strings.TrimSpace(tok.AccessToken) == "" {
		return fmt.Errorf("pikpak access token unavailable; restore in browser instead")
	}
	payload, _ := json.Marshal(map[string][]string{"ids": {rawID}})
	endpoint := strings.TrimRight(pikpakAPIBaseURL, "/") + "/drive/v1/files:batchUntrash"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(payload))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(tok.AccessToken))
	req.Header.Set("Content-Type", "application/json")
	client := newPlainHTTPClient(trashRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("pikpak restore failed: %w", err)
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("pikpak restore HTTP %d", resp.StatusCode)
	}
	return nil
}

func deletePikPakTrashItem(ctx context.Context, remote, itemID string) error {
	ref := decodePikPakTrashRef(itemID)
	targetPath := strings.TrimSpace(ref.Path)
	if targetPath == "" || containsDotDotSegment(targetPath) || strings.ContainsRune(targetPath, '\x00') {
		return fmt.Errorf("invalid PikPak trash item path")
	}
	f, err := fs.NewFs(ctx, remote+",trashed_only=true,hard_delete=true:")
	if err != nil {
		return fmt.Errorf("pikpak trash open failed: %w", err)
	}
	resp := deleteFsEntry(ctx, f, targetPath, "")
	if !resp.Success {
		return fmt.Errorf("%s", resp.Error)
	}
	return nil
}

func listJottacloudTrashItems(ctx context.Context, remote string) (TrashListResponse, error) {
	res, err := listRcloneTrashedOnly(ctx, remote, "jottacloud", false, false, "https://www.jottacloud.com/web/trash")
	if err != nil {
		return TrashListResponse{}, err
	}
	res.Warning = "Jottacloud supports listing and emptying Trash here. Open Trash in browser to restore individual files."
	return res, nil
}

// --- Empty-Only Clouds (Proton Drive, Filen, Put.io, Mail.ru) ---

func listCleanUpOnlyTrash(remoteType string) TrashListResponse {
	var webURL string
	var label string
	switch remoteType {
	case "protondrive":
		webURL = "https://drive.proton.me/u/0/trash"
		label = "Proton Drive"
	case "filen":
		webURL = "https://drive.filen.io"
		label = "Filen"
	case "putio":
		webURL = "https://app.put.io/files"
		label = "put.io"
	case "mailru":
		webURL = "https://cloud.mail.ru/trashbin/"
		label = "Mail.ru Cloud"
	default:
		label = remoteType
	}
	return TrashListResponse{
		Items:              []TrashItem{},
		SupportsEmptyTrash: true,
		WebTrashURL:        webURL,
		Warning:            fmt.Sprintf("%s does not expose individual Trash item listing via API. You can empty Trash here or open it in browser to view and restore items.", label),
	}
}

func emptyViaRcloneCleanUp(ctx context.Context, remote string) error {
	f, _, _, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return fmt.Errorf("failed to open remote %q: %w", remote, err)
	}
	cleanUp := f.Features().CleanUp
	if cleanUp == nil {
		return fmt.Errorf("empty trash is not supported on remote %q", remote)
	}
	return cleanUp(ctx)
}
