package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"strings"
	"time"

	"github.com/t3rm1n4l/go-mega"
)

// --- MEGA Shared with Me ---

func listMegaSharedItems(ctx context.Context, mem *MemoryStorage, remote, folderID, parentPath string) (SharedListResponse, error) {
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return SharedListResponse{}, err
	}

	var nodes []*mega.Node
	if folderID == "" {
		nodes = m.FS.GetSharedRoots()
	} else {
		parent := m.FS.HashLookup(folderID)
		if parent == nil {
			return SharedListResponse{}, fmt.Errorf("MEGA shared folder %q not found", folderID)
		}
		nodes, err = m.FS.GetChildren(parent)
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("MEGA shared list failed: %w", err)
		}
	}

	items := make([]SharedItem, 0, len(nodes))
	for _, n := range nodes {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		if n == nil {
			continue
		}
		isDir := n.GetType() == mega.FOLDER || folderID == ""
		itemPath := n.GetName()
		if parentPath != "" {
			itemPath = path.Join(parentPath, n.GetName())
		}
		modTime := ""
		if !n.GetTimeStamp().IsZero() {
			modTime = n.GetTimeStamp().UTC().Format(time.RFC3339)
		}
		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: "mega",
			ID:         n.GetHash(),
			Name:       n.GetName(),
			Path:       itemPath,
			IsDir:      isDir,
			Size:       n.GetSize(),
			ModTime:    modTime,
			SharedTime: modTime,
		})
	}
	return SharedListResponse{Items: items}, nil
}

type megaDownloadReader struct {
	ctx        context.Context
	dl         *mega.Download
	nextChunk  int
	totalChunk int
	buf        []byte
	closed     bool
}

func (r *megaDownloadReader) Read(p []byte) (int, error) {
	for len(r.buf) == 0 {
		if r.ctx.Err() != nil {
			return 0, r.ctx.Err()
		}
		if r.nextChunk >= r.totalChunk {
			return 0, io.EOF
		}
		chunk, err := r.dl.DownloadChunk(r.nextChunk)
		if err != nil {
			return 0, err
		}
		r.nextChunk++
		r.buf = chunk
	}
	n := copy(p, r.buf)
	r.buf = r.buf[n:]
	return n, nil
}

func (r *megaDownloadReader) Close() error {
	if r.closed {
		return nil
	}
	r.closed = true
	return r.dl.Finish()
}

func openMegaSharedStream(ctx context.Context, mem *MemoryStorage, remote, itemID string) (io.ReadCloser, int64, error) {
	m, err := getMegaClient(ctx, mem, remote)
	if err != nil {
		return nil, -1, err
	}
	node := m.FS.HashLookup(strings.TrimSpace(itemID))
	if node == nil {
		return nil, -1, fmt.Errorf("MEGA shared item %q not found", itemID)
	}
	dl, err := m.NewDownload(node)
	if err != nil {
		return nil, -1, fmt.Errorf("MEGA shared download init failed: %w", err)
	}
	return &megaDownloadReader{
		ctx:        ctx,
		dl:         dl,
		totalChunk: dl.Chunks(),
	}, node.GetSize(), nil
}

// --- pCloud Shared with Me ---

func listPCloudSharedItems(ctx context.Context, mem *MemoryStorage, remote, folderID, parentPath string) (SharedListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("pcloud shared auth error: %w", err)
	}

	if folderID == "" {
		body, err := doPCloudGetJSON(ctx, client, mem, remote, "/listshares", url.Values{
			"nooutgoing": {"1"},
			"norequests": {"1"},
		})
		if err != nil {
			return SharedListResponse{}, err
		}
		var parsed struct {
			Shares struct {
				Incoming []struct {
					FolderID  int64  `json:"folderid"`
					ShareName string `json:"sharename"`
					FromMail  string `json:"frommail"`
					Created   string `json:"created"`
					CanModify bool   `json:"canmodify"`
				} `json:"incoming"`
			} `json:"shares"`
		}
		if err := json.Unmarshal(body, &parsed); err != nil {
			return SharedListResponse{}, fmt.Errorf("pcloud shared parse error: %w", err)
		}
		items := make([]SharedItem, 0, len(parsed.Shares.Incoming))
		for _, s := range parsed.Shares.Incoming {
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
			if s.FolderID <= 0 {
				continue
			}
			name := strings.TrimSpace(s.ShareName)
			if name == "" {
				name = fmt.Sprintf("Shared folder %d", s.FolderID)
			}
			items = append(items, SharedItem{
				Remote:        remote,
				RemoteType:    "pcloud",
				ID:            strconv.FormatInt(s.FolderID, 10),
				Name:          name,
				Path:          name,
				IsDir:         true,
				SharedTime:    parsePCloudTime(s.Created),
				SharedBy:      s.FromMail,
				SharedByEmail: s.FromMail,
				CanWrite:      s.CanModify,
			})
		}
		return SharedListResponse{Items: items}, nil
	}

	if _, parseErr := strconv.ParseInt(folderID, 10, 64); parseErr != nil {
		return SharedListResponse{}, fmt.Errorf("invalid pCloud folder ID")
	}
	body, err := doPCloudGetJSON(ctx, client, mem, remote, "/listfolder", url.Values{
		"folderid": {folderID},
	})
	if err != nil {
		return SharedListResponse{}, err
	}
	var parsed struct {
		Metadata struct {
			Contents []pcloudTrashItem `json:"contents"`
		} `json:"metadata"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return SharedListResponse{}, fmt.Errorf("pcloud folder parse error: %w", err)
	}
	items := make([]SharedItem, 0, len(parsed.Metadata.Contents))
	for _, entry := range parsed.Metadata.Contents {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		id := strconv.FormatInt(entry.FileID, 10)
		if entry.IsFolder {
			id = strconv.FormatInt(entry.FolderID, 10)
		}
		itemPath := entry.Name
		if parentPath != "" {
			itemPath = path.Join(parentPath, entry.Name)
		}
		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: "pcloud",
			ID:         id,
			Name:       entry.Name,
			Path:       itemPath,
			IsDir:      entry.IsFolder,
			Size:       entry.Size,
			ModTime:    parsePCloudTime(entry.Modified),
			MimeType:   entry.ContentType,
		})
	}
	return SharedListResponse{Items: items}, nil
}

func openPCloudSharedStream(ctx context.Context, mem *MemoryStorage, remote, itemID string) (io.ReadCloser, int64, error) {
	if _, parseErr := strconv.ParseInt(strings.TrimSpace(itemID), 10, 64); parseErr != nil {
		return nil, -1, fmt.Errorf("invalid pCloud file ID")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "pcloud", 0)
	if err != nil {
		return nil, -1, fmt.Errorf("pcloud shared download auth error: %w", err)
	}
	body, err := doPCloudGetJSON(ctx, client, mem, remote, "/getfilelink", url.Values{
		"fileid": {strings.TrimSpace(itemID)},
	})
	if err != nil {
		return nil, -1, err
	}
	var parsed struct {
		Hosts []string `json:"hosts"`
		Path  string   `json:"path"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil || len(parsed.Hosts) == 0 || parsed.Path == "" {
		return nil, -1, fmt.Errorf("pcloud getfilelink returned no download URL")
	}
	host := strings.TrimSpace(parsed.Hosts[0])
	allowHTTP := strings.HasPrefix(pcloudAPIBaseOverride, "http://")
	if !isValidPCloudHostname(host) && !(allowHTTP && isLoopbackHost(host)) {
		return nil, -1, fmt.Errorf("invalid pcloud download host")
	}
	scheme := "https"
	if allowHTTP {
		scheme = "http"
	}
	downloadURL := scheme + "://" + host + parsed.Path
	resp, err := openHTTPStreamWithCleanRedirect(ctx, newPlainHTTPClient(0), downloadURL, nil)
	if err != nil {
		return nil, -1, err
	}
	return resp.Body, resp.ContentLength, nil
}

// --- Koofr Shared with Me ---

func listKoofrSharedItems(ctx context.Context, mem *MemoryStorage, remote, remoteDriveID, folderPath string) (SharedListResponse, error) {
	client, _, err := getKoofrClient(ctx, mem, remote)
	if err != nil {
		return SharedListResponse{}, err
	}

	if remoteDriveID == "" {
		mounts, err := client.Mounts()
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("koofr mounts list failed: %w", err)
		}
		items := make([]SharedItem, 0)
		seen := make(map[string]bool)
		for _, m := range mounts {
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
			if !m.IsShared || m.IsPrimary || m.Id == "" {
				continue
			}
			seen[m.Id] = true
			items = append(items, SharedItem{
				Remote:        remote,
				RemoteType:    "koofr",
				ID:            m.Id,
				RemoteDriveID: m.Id,
				Name:          m.Name,
				Path:          "",
				IsDir:         true,
				SharedBy:      m.Owner.Name,
				SharedByEmail: m.Owner.Email,
				CanWrite:      m.Permissions.Write,
			})
		}
		if sharedList, sErr := client.Shared(); sErr == nil {
			for _, s := range sharedList {
				if len(items) >= sharedMaxItemsPerFolder {
					break
				}
				if s.Mount.Id == "" || seen[s.Mount.Id] {
					continue
				}
				if s.Mount.IsPrimary {
					continue
				}
				seen[s.Mount.Id] = true
				modTime := ""
				if s.Modified > 0 {
					modTime = time.UnixMilli(s.Modified).UTC().Format(time.RFC3339)
				}
				items = append(items, SharedItem{
					Remote:        remote,
					RemoteType:    "koofr",
					ID:            s.Mount.Id,
					RemoteDriveID: s.Mount.Id,
					Name:          s.Name,
					Path:          "",
					IsDir:         true,
					Size:          s.Size,
					ModTime:       modTime,
					SharedTime:    modTime,
					SharedBy:      s.Mount.Owner.Name,
					SharedByEmail: s.Mount.Owner.Email,
					CanWrite:      s.Mount.Permissions.Write,
				})
			}
		}
		return SharedListResponse{Items: items}, nil
	}

	listPath := "/" + strings.TrimLeft(sanitizeRelativePath(folderPath), "/")
	files, err := client.FilesList(remoteDriveID, listPath)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("koofr shared list failed: %w", err)
	}
	items := make([]SharedItem, 0, len(files))
	for _, f := range files {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		isDir := strings.EqualFold(f.Type, "dir")
		relPath := f.Name
		if folderPath != "" {
			relPath = path.Join(folderPath, f.Name)
		}
		modTime := ""
		if f.Modified > 0 {
			modTime = time.UnixMilli(f.Modified).UTC().Format(time.RFC3339)
		}
		items = append(items, SharedItem{
			Remote:        remote,
			RemoteType:    "koofr",
			ID:            remoteDriveID + ":" + relPath,
			RemoteDriveID: remoteDriveID,
			Name:          f.Name,
			Path:          relPath,
			IsDir:         isDir,
			Size:          f.Size,
			ModTime:       modTime,
			MimeType:      f.ContentType,
		})
	}
	return SharedListResponse{Items: items}, nil
}

func openKoofrSharedStream(ctx context.Context, mem *MemoryStorage, remote, remoteDriveID, itemPath string) (io.ReadCloser, int64, error) {
	client, _, err := getKoofrClient(ctx, mem, remote)
	if err != nil {
		return nil, -1, err
	}
	cleanPath := "/" + strings.TrimLeft(sanitizeRelativePath(itemPath), "/")
	rc, err := client.FilesGet(strings.TrimSpace(remoteDriveID), cleanPath)
	if err != nil {
		return nil, -1, fmt.Errorf("koofr shared download failed: %w", err)
	}
	return rc, -1, nil
}

// --- Infomaniak kDrive Shared with Me ---

func listKDriveSharedItems(ctx context.Context, mem *MemoryStorage, remote, folderID, parentPath string) (SharedListResponse, error) {
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return SharedListResponse{}, err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("kdrive shared auth error: %w", err)
	}
	base := resolveKDriveAPIBase(mem, remote)

	var endpoint string
	if folderID == "" {
		endpoint = fmt.Sprintf("%s/3/drive/%s/files/shared-with-me?per_page=100", base, url.PathEscape(driveID))
	} else {
		if !isValidTrashEntryID(folderID) {
			return SharedListResponse{}, fmt.Errorf("invalid kDrive folder ID")
		}
		endpoint = fmt.Sprintf("%s/3/drive/%s/files/%s/files?per_page=100", base, url.PathEscape(driveID), url.PathEscape(folderID))
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return SharedListResponse{}, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("kdrive shared list failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return SharedListResponse{}, readErr
	}
	if folderID == "" && (resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusNotFound) {
		// Gracefully fall back to empty list with warning on single-user plans lacking shared-with-me.
		return SharedListResponse{
			Items:   []SharedItem{},
			Warning: "Infomaniak kDrive returned no shared-with-me access for this drive.",
		}, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return SharedListResponse{}, fmt.Errorf("kdrive shared list HTTP %d", resp.StatusCode)
	}

	var parsed struct {
		Data []struct {
			ID           json.RawMessage `json:"id"`
			Name         string          `json:"name"`
			Type         string          `json:"type"`
			Size         int64           `json:"size"`
			MimeType     string          `json:"mime_type"`
			LastModified int64           `json:"last_modified_at"`
			Capabilities struct {
				CanWrite bool `json:"can_write"`
			} `json:"capabilities"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return SharedListResponse{}, fmt.Errorf("kdrive shared parse error: %w", err)
	}
	items := make([]SharedItem, 0, len(parsed.Data))
	for _, e := range parsed.Data {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		idStr := strings.Trim(string(e.ID), `" `)
		if idStr == "" {
			continue
		}
		itemPath := e.Name
		if parentPath != "" {
			itemPath = path.Join(parentPath, e.Name)
		}
		modTime := ""
		if e.LastModified > 0 {
			modTime = time.Unix(e.LastModified, 0).UTC().Format(time.RFC3339)
		}
		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: "kdrive",
			ID:         idStr,
			Name:       e.Name,
			Path:       itemPath,
			IsDir:      strings.EqualFold(e.Type, "dir"),
			Size:       e.Size,
			ModTime:    modTime,
			MimeType:   e.MimeType,
			CanWrite:   e.Capabilities.CanWrite,
		})
	}
	return SharedListResponse{Items: items}, nil
}

func openKDriveSharedStream(ctx context.Context, mem *MemoryStorage, remote, itemID string) (io.ReadCloser, int64, error) {
	if !isValidTrashEntryID(itemID) {
		return nil, -1, fmt.Errorf("invalid kDrive file ID")
	}
	driveID, err := getKDriveID(mem, remote)
	if err != nil {
		return nil, -1, err
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "kdrive", 0)
	if err != nil {
		return nil, -1, fmt.Errorf("kdrive shared download auth error: %w", err)
	}
	endpoint := fmt.Sprintf("%s/2/drive/%s/files/%s/download", resolveKDriveAPIBase(mem, remote), url.PathEscape(driveID), url.PathEscape(itemID))
	resp, err := openHTTPStreamWithCleanRedirect(ctx, client, endpoint, nil)
	if err != nil {
		return nil, -1, err
	}
	return resp.Body, resp.ContentLength, nil
}

// --- Box Shared with Me ---

func listBoxSharedItems(ctx context.Context, mem *MemoryStorage, remote, folderID, parentPath string) (SharedListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "box", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("box shared auth error: %w", err)
	}
	isRoot := folderID == ""
	targetFolder := folderID
	var myUserID string
	if isRoot {
		targetFolder = "0"
		myUserID, err = getBoxCurrentUserID(ctx, mem, remote, client)
		if err != nil {
			return SharedListResponse{}, err
		}
	} else if !isValidTrashEntryID(targetFolder) {
		return SharedListResponse{}, fmt.Errorf("invalid Box folder ID")
	}

	base := strings.TrimRight(boxAPIBaseURL, "/")
	items := make([]SharedItem, 0)
	offset := 0
	const pageSize = 100

	for page := 0; page < 5 && len(items) < sharedMaxItemsPerFolder; page++ {
		q := url.Values{}
		q.Set("fields", "type,id,name,size,modified_at,owned_by,permissions,shared_link")
		q.Set("limit", strconv.Itoa(pageSize))
		q.Set("offset", strconv.Itoa(offset))

		endpoint := fmt.Sprintf("%s/folders/%s/items?%s", base, url.PathEscape(targetFolder), q.Encode())
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
		if err != nil {
			return SharedListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("box shared list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
		resp.Body.Close()
		if readErr != nil {
			return SharedListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return SharedListResponse{}, fmt.Errorf("box shared list HTTP %d", resp.StatusCode)
		}
		var parsed struct {
			TotalCount int `json:"total_count"`
			Entries    []struct {
				Type       string `json:"type"`
				ID         string `json:"id"`
				Name       string `json:"name"`
				Size       int64  `json:"size"`
				ModifiedAt string `json:"modified_at"`
				OwnedBy    struct {
					ID    string `json:"id"`
					Name  string `json:"name"`
					Login string `json:"login"`
				} `json:"owned_by"`
				Permissions struct {
					CanUpload bool `json:"can_upload"`
				} `json:"permissions"`
				SharedLink struct {
					URL string `json:"url"`
				} `json:"shared_link"`
			} `json:"entries"`
		}
		if err := json.Unmarshal(body, &parsed); err != nil {
			return SharedListResponse{}, fmt.Errorf("box shared parse error: %w", err)
		}
		for _, e := range parsed.Entries {
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
			if isRoot && myUserID != "" && e.OwnedBy.ID == myUserID {
				continue
			}
			itemPath := e.Name
			if parentPath != "" {
				itemPath = path.Join(parentPath, e.Name)
			}
			items = append(items, SharedItem{
				Remote:        remote,
				RemoteType:    "box",
				ID:            e.ID,
				Name:          e.Name,
				Path:          itemPath,
				IsDir:         strings.EqualFold(e.Type, "folder"),
				Size:          e.Size,
				ModTime:       e.ModifiedAt,
				SharedBy:      e.OwnedBy.Name,
				SharedByEmail: e.OwnedBy.Login,
				WebURL:        e.SharedLink.URL,
				CanWrite:      e.Permissions.CanUpload,
			})
		}
		offset += len(parsed.Entries)
		if len(parsed.Entries) == 0 || offset >= parsed.TotalCount {
			break
		}
	}
	return SharedListResponse{Items: items}, nil
}

func openBoxSharedStream(ctx context.Context, mem *MemoryStorage, remote, itemID string) (io.ReadCloser, int64, error) {
	if !isValidTrashEntryID(itemID) {
		return nil, -1, fmt.Errorf("invalid Box file ID")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "box", 0)
	if err != nil {
		return nil, -1, fmt.Errorf("box shared download auth error: %w", err)
	}
	endpoint := fmt.Sprintf("%s/files/%s/content", strings.TrimRight(boxAPIBaseURL, "/"), url.PathEscape(itemID))
	resp, err := openHTTPStreamWithCleanRedirect(ctx, client, endpoint, nil)
	if err != nil {
		return nil, -1, err
	}
	return resp.Body, resp.ContentLength, nil
}

// --- Yandex Disk Shared with Me ---

func listYandexSharedItems(ctx context.Context, mem *MemoryStorage, remote, folderPath string) (SharedListResponse, error) {
	if strings.TrimSpace(folderPath) != "" {
		return listRcloneSharedSubdir(ctx, remote, "yandex", folderPath)
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "yandex", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("yandex shared auth error: %w", err)
	}
	q := url.Values{}
	q.Set("path", "/")
	q.Set("limit", "100")
	endpoint := strings.TrimRight(yandexAPIBaseURL, "/") + "/resources?" + q.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return SharedListResponse{}, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("yandex shared list failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return SharedListResponse{}, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return SharedListResponse{}, fmt.Errorf("yandex shared list HTTP %d", resp.StatusCode)
	}
	var parsed struct {
		Embedded struct {
			Items []struct {
				Name     string `json:"name"`
				Path     string `json:"path"`
				Type     string `json:"type"`
				Size     int64  `json:"size"`
				MimeType string `json:"mime_type"`
				Modified string `json:"modified"`
				Share    *struct {
					IsOwned bool   `json:"is_owned"`
					Rights  string `json:"rights"`
				} `json:"share"`
			} `json:"items"`
		} `json:"_embedded"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil {
		return SharedListResponse{}, fmt.Errorf("yandex shared parse error: %w", err)
	}
	items := make([]SharedItem, 0)
	for _, e := range parsed.Embedded.Items {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		if e.Share == nil || e.Share.IsOwned {
			continue
		}
		relPath := strings.TrimLeft(strings.TrimPrefix(e.Path, "disk:/"), "/")
		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: "yandex",
			ID:         relPath,
			Name:       e.Name,
			Path:       relPath,
			IsDir:      strings.EqualFold(e.Type, "dir"),
			Size:       e.Size,
			ModTime:    e.Modified,
			MimeType:   e.MimeType,
			CanWrite:   strings.EqualFold(e.Share.Rights, "rw"),
			IsMounted:  true,
		})
	}
	return SharedListResponse{Items: items}, nil
}

// --- Seafile Shared with Me ---

func listSeafileSharedItems(ctx context.Context, mem *MemoryStorage, remote, remoteDriveID, folderPath string) (SharedListResponse, error) {
	baseURL, token, client, err := getSeafileAuth(ctx, mem, remote)
	if err != nil {
		return SharedListResponse{}, err
	}

	if remoteDriveID == "" {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/api2/beshared-repos/", nil)
		if err != nil {
			return SharedListResponse{}, err
		}
		req.Header.Set("Authorization", "Token "+token)
		resp, err := client.Do(req)
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("seafile shared repos failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
		resp.Body.Close()
		if readErr != nil {
			return SharedListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return SharedListResponse{}, fmt.Errorf("seafile shared repos HTTP %d", resp.StatusCode)
		}
		var repos []struct {
			RepoID     string `json:"repo_id"`
			RepoName   string `json:"repo_name"`
			User       string `json:"user"`
			Permission string `json:"permission"`
		}
		if err := json.Unmarshal(body, &repos); err != nil {
			return SharedListResponse{}, fmt.Errorf("seafile shared repos parse error: %w", err)
		}
		items := make([]SharedItem, 0, len(repos))
		for _, r := range repos {
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
			if r.RepoID == "" {
				continue
			}
			items = append(items, SharedItem{
				Remote:        remote,
				RemoteType:    "seafile",
				ID:            r.RepoID,
				RemoteDriveID: r.RepoID,
				Name:          r.RepoName,
				Path:          "",
				IsDir:         true,
				SharedBy:      r.User,
				SharedByEmail: r.User,
				CanWrite:      strings.EqualFold(r.Permission, "rw"),
			})
		}
		return SharedListResponse{Items: items}, nil
	}

	if !isValidCloudResourceID(remoteDriveID) {
		return SharedListResponse{}, fmt.Errorf("invalid Seafile repository ID")
	}
	dirParam := "/" + strings.TrimLeft(sanitizeRelativePath(folderPath), "/")
	endpoint := fmt.Sprintf("%s/api2/repos/%s/dir/?p=%s", baseURL, url.PathEscape(remoteDriveID), url.QueryEscape(dirParam))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return SharedListResponse{}, err
	}
	req.Header.Set("Authorization", "Token "+token)
	resp, err := client.Do(req)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("seafile shared dir failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return SharedListResponse{}, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return SharedListResponse{}, fmt.Errorf("seafile shared dir HTTP %d", resp.StatusCode)
	}
	var entries []struct {
		ID    string `json:"id"`
		Name  string `json:"name"`
		Type  string `json:"type"`
		Size  int64  `json:"size"`
		MTime int64  `json:"mtime"`
	}
	if err := json.Unmarshal(body, &entries); err != nil {
		return SharedListResponse{}, fmt.Errorf("seafile shared dir parse error: %w", err)
	}
	items := make([]SharedItem, 0, len(entries))
	for _, e := range entries {
		if len(items) >= sharedMaxItemsPerFolder {
			break
		}
		relPath := e.Name
		if folderPath != "" {
			relPath = path.Join(folderPath, e.Name)
		}
		modTime := ""
		if e.MTime > 0 {
			modTime = time.Unix(e.MTime, 0).UTC().Format(time.RFC3339)
		}
		items = append(items, SharedItem{
			Remote:        remote,
			RemoteType:    "seafile",
			ID:            e.ID,
			RemoteDriveID: remoteDriveID,
			Name:          e.Name,
			Path:          relPath,
			IsDir:         strings.EqualFold(e.Type, "dir"),
			Size:          e.Size,
			ModTime:       modTime,
		})
	}
	return SharedListResponse{Items: items}, nil
}

func openSeafileSharedStream(ctx context.Context, mem *MemoryStorage, remote, remoteDriveID, itemPath string) (io.ReadCloser, int64, error) {
	if !isValidCloudResourceID(remoteDriveID) {
		return nil, -1, fmt.Errorf("invalid Seafile repository ID")
	}
	baseURL, token, client, err := getSeafileAuth(ctx, mem, remote)
	if err != nil {
		return nil, -1, err
	}
	fileParam := "/" + strings.TrimLeft(sanitizeRelativePath(itemPath), "/")
	endpoint := fmt.Sprintf("%s/api2/repos/%s/file/?p=%s", baseURL, url.PathEscape(strings.TrimSpace(remoteDriveID)), url.QueryEscape(fileParam))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, -1, err
	}
	req.Header.Set("Authorization", "Token "+token)
	resp, err := client.Do(req)
	if err != nil {
		return nil, -1, fmt.Errorf("seafile download link failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, 16*1024))
	resp.Body.Close()
	if readErr != nil {
		return nil, -1, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, -1, fmt.Errorf("seafile download link HTTP %d", resp.StatusCode)
	}
	downloadURL := strings.TrimSpace(string(body))
	downloadURL = strings.Trim(downloadURL, `"`)
	if downloadURL == "" {
		return nil, -1, fmt.Errorf("seafile returned empty download URL")
	}
	dlParsed, parseErr := url.Parse(downloadURL)
	if parseErr != nil || dlParsed.Host == "" {
		return nil, -1, fmt.Errorf("seafile returned invalid download URL")
	}
	dlScheme := strings.ToLower(dlParsed.Scheme)
	if dlScheme != "https" && !(dlScheme == "http" && (strings.HasPrefix(baseURL, "http://") || isLoopbackHost(dlParsed.Host))) {
		return nil, -1, fmt.Errorf("seafile returned disallowed download URL scheme %q", dlParsed.Scheme)
	}
	dlParsed.User = nil
	dlResp, err := openHTTPStreamWithCleanRedirect(ctx, newPlainHTTPClient(0), dlParsed.String(), nil)
	if err != nil {
		return nil, -1, err
	}
	return dlResp.Body, dlResp.ContentLength, nil
}

// --- Google Photos Shared Albums ---

func listGooglePhotosSharedItems(ctx context.Context, remote, folderPath string) (SharedListResponse, error) {
	clean := strings.Trim(strings.ReplaceAll(folderPath, `\`, "/"), "/")
	target := "shared-album"
	if clean != "" {
		if strings.HasPrefix(clean, "shared-album/") || clean == "shared-album" {
			target = clean
		} else {
			target = path.Join("shared-album", clean)
		}
	}
	return listRcloneSharedSubdir(ctx, remote, "google photos", target)
}
