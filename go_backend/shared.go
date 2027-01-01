package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/config/obscure"
	"github.com/rclone/rclone/fs/object"
	"github.com/rclone/rclone/fs/operations"
)

const (
	sharedRemotePrefix           = "__uc_shared__:"
	sharedListRequestTimeout     = 20 * time.Second
	sharedMaxItemsPerFolder      = 300
	sharedSearchDefaultMaxDepth  = 6
	sharedSearchMaxVisitedDirs   = 150
	maxSharedMetadataPayloadSize = 4 * 1024 * 1024 // 4 MB safety cap for JSON API pages
)

// Package-level Dropbox API bases overridable in unit tests.
var dropboxAPIBaseURL = "https://api.dropboxapi.com"
var dropboxContentAPIBaseURL = "https://content.dropboxapi.com"

// SharedItem represents a file or folder shared with the user on a supported cloud provider.
type SharedItem struct {
	Remote            string `json:"remote"`
	RemoteType        string `json:"remote_type"`
	ID                string `json:"id"`
	RemoteDriveID     string `json:"remote_drive_id,omitempty"`
	Name              string `json:"name"`
	Path              string `json:"path"`
	IsDir             bool   `json:"is_dir"`
	Size              int64  `json:"size"`
	ModTime           string `json:"mod_time,omitempty"`
	SharedTime        string `json:"shared_time,omitempty"`
	MimeType          string `json:"mime_type,omitempty"`
	SharedBy          string `json:"shared_by,omitempty"`
	SharedByEmail     string `json:"shared_by_email,omitempty"`
	WebURL            string `json:"web_url,omitempty"`
	CanWrite          bool   `json:"can_write"`
	CanDownload       bool   `json:"can_download"`
	IsMounted         bool   `json:"is_mounted"`
	IsGoogleNativeDoc bool   `json:"is_google_native_doc,omitempty"`
	ResourceKey       string `json:"resource_key,omitempty"`
}

// SharedListResponse is returned by ListSharedWithMeInternal.
type SharedListResponse struct {
	Items   []SharedItem `json:"items"`
	Warning string       `json:"warning,omitempty"`
}

// SharedTransferRequest describes a streaming download or cloud-to-cloud copy of a shared file.
type SharedTransferRequest struct {
	Remote        string `json:"remote"`
	RemoteType    string `json:"remote_type,omitempty"`
	ItemID        string `json:"item_id,omitempty"`
	RemoteDriveID string `json:"remote_drive_id,omitempty"`
	ItemPath      string `json:"item_path,omitempty"`
	ItemName      string `json:"item_name"`
	MimeType      string `json:"mime_type,omitempty"`
	Size          int64  `json:"size,omitempty"`
	IsMounted     bool   `json:"is_mounted,omitempty"`
	WebURL        string `json:"web_url,omitempty"`
	ResourceKey   string `json:"resource_key,omitempty"`
	DstRemote     string `json:"dst_remote"`
	DstPath       string `json:"dst_path"`
}

// WebOpenURLResult is returned by GetWebOpenURLInternal.
type WebOpenURLResult struct {
	URL      string `json:"url,omitempty"`
	MimeType string `json:"mime_type,omitempty"`
}

func isSharedRemoteKey(remote string) bool {
	return strings.HasPrefix(strings.TrimSpace(remote), sharedRemotePrefix)
}

func stripSharedRemotePrefix(remote string) string {
	trimmed := strings.TrimSpace(remote)
	if strings.HasPrefix(trimmed, sharedRemotePrefix) {
		return strings.TrimSpace(strings.TrimPrefix(trimmed, sharedRemotePrefix))
	}
	return trimmed
}

func remoteSupportsSharedWithMe(mem *MemoryStorage, remoteName, remoteType string) bool {
	switch strings.ToLower(strings.TrimSpace(remoteType)) {
	case "drive", "onedrive", "dropbox",
		"mega", "pcloud", "koofr", "kdrive", "box", "yandex", "seafile", "google photos":
		return true
	case "webdav":
		return mem != nil && isNextcloudOrOwnCloud(mem, remoteName)
	default:
		return false
	}
}

func sharedItemSupportsDownload(item SharedItem) bool {
	if item.IsDir {
		return false
	}
	switch strings.ToLower(strings.TrimSpace(item.RemoteType)) {
	case "drive":
		if strings.TrimSpace(item.ID) == "" {
			return false
		}
		if isGoogleNativeDocMime(item.MimeType) && !isExportableGoogleNativeDocMime(item.MimeType) {
			return false
		}
		return true
	case "onedrive", "mega", "pcloud", "kdrive", "box":
		return strings.TrimSpace(item.ID) != ""
	case "webdav", "yandex", "google photos":
		return strings.TrimSpace(item.Path) != ""
	case "koofr", "seafile":
		return strings.TrimSpace(item.RemoteDriveID) != "" && strings.TrimSpace(item.Path) != ""
	case "dropbox":
		if item.IsMounted && strings.TrimSpace(item.Path) != "" {
			return true
		}
		lower := strings.ToLower(item.WebURL)
		return strings.Contains(lower, "dropbox.com/s/") ||
			strings.Contains(lower, "dropbox.com/scl/fi/") ||
			strings.Contains(lower, "dropbox.com/scl/fo/") ||
			strings.Contains(lower, "dropbox.com/sh/")
	default:
		return false
	}
}

func isGoogleNativeDocMime(mimeType string) bool {
	m := strings.ToLower(strings.TrimSpace(mimeType))
	return strings.HasPrefix(m, "application/vnd.google-apps.") &&
		m != "application/vnd.google-apps.folder" &&
		m != "application/vnd.google-apps.shortcut"
}

func isExportableGoogleNativeDocMime(mimeType string) bool {
	switch strings.ToLower(strings.TrimSpace(mimeType)) {
	case "application/vnd.google-apps.document",
		"application/vnd.google-apps.spreadsheet",
		"application/vnd.google-apps.presentation",
		"application/vnd.google-apps.drawing",
		"application/vnd.google-apps.script":
		return true
	default:
		return false
	}
}

func googleDocExportSpec(mimeType string) (exportMime string, ext string) {
	switch strings.ToLower(strings.TrimSpace(mimeType)) {
	case "application/vnd.google-apps.document":
		return "application/vnd.openxmlformats-officedocument.wordprocessingml.document", ".docx"
	case "application/vnd.google-apps.spreadsheet":
		return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", ".xlsx"
	case "application/vnd.google-apps.presentation":
		return "application/vnd.openxmlformats-officedocument.presentationml.presentation", ".pptx"
	case "application/vnd.google-apps.drawing":
		return "application/pdf", ".pdf"
	case "application/vnd.google-apps.script":
		return "application/vnd.google-apps.script+json", ".json"
	default:
		return "", ""
	}
}

func resolveOneDriveGraphRoot(mem *MemoryStorage, remote string) string {
	region, _ := mem.GetValue(remote, "region")
	region = strings.ToLower(strings.TrimSpace(region))
	graphBase, ok := oneDriveGraphBase[region]
	if !ok {
		graphBase = oneDriveGraphBase["global"]
	}
	graphRoot := strings.TrimRight(graphBase, "/") + "/v1.0"
	if tenantURL, ok := mem.GetValue(remote, "tenant_url"); ok && strings.TrimSpace(tenantURL) != "" {
		if normalized, err := normalizeSecureAPIBaseURL(tenantURL); err == nil {
			graphRoot = normalized + "/v2.0"
		}
	}
	return graphRoot
}

func parseNextcloudWebdavURL(rawRemoteURL string) (*url.URL, string, string, bool) {
	u, err := url.Parse(strings.TrimSpace(rawRemoteURL))
	if err != nil || u.Scheme == "" || u.Host == "" {
		return nil, "", "", false
	}
	// Never retain embedded URL userinfo so error strings cannot echo credentials.
	u.User = nil

	escapedPath := u.Path
	lowerPath := strings.ToLower(escapedPath)
	var basePath string
	var subRoot string

	if idx := strings.Index(lowerPath, "/remote.php/dav/files/"); idx >= 0 {
		basePath = escapedPath[:idx]
		after := strings.TrimLeft(escapedPath[idx+len("/remote.php/dav/files/"):], "/")
		if slash := strings.Index(after, "/"); slash >= 0 {
			subRoot = strings.Trim(after[slash+1:], "/")
		}
	} else if idx := strings.Index(lowerPath, "/remote.php/webdav"); idx >= 0 {
		basePath = escapedPath[:idx]
		subRoot = strings.Trim(escapedPath[idx+len("/remote.php/webdav"):], "/")
	} else {
		basePath = strings.TrimRight(escapedPath, "/")
	}

	return u, basePath, subRoot, true
}

func applyNextcloudAuthHeaders(req *http.Request, mem *MemoryStorage, remote string) {
	req.Header.Set("OCS-APIRequest", "true")
	if bearer, ok := mem.GetValue(remote, "bearer_token"); ok && strings.TrimSpace(bearer) != "" {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(bearer))
		return
	}
	if user, ok := mem.GetValue(remote, "user"); ok && user != "" {
		rawPass, _ := mem.GetValue(remote, "pass")
		pass := rawPass
		if revealed, revErr := obscure.Reveal(rawPass); revErr == nil {
			pass = revealed
		}
		req.SetBasicAuth(user, pass)
	}
}

// ListSharedWithMeInternal lists root "Shared with me" entries or children inside a shared folder
// for a single configured cloud remote.
func ListSharedWithMeInternal(remote, folderID, remoteDriveID, folderPath string) Response {
	baseRemote := stripSharedRemotePrefix(remote)
	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote name cannot be empty"))
	}
	if containsDotDotSegment(folderPath) {
		return ResponseError(fmt.Errorf("invalid folderPath %q: path traversal is not allowed", folderPath))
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
	if !remoteSupportsSharedWithMe(mem, baseRemote, remoteType) {
		return ResponseSuccess(SharedListResponse{Items: []SharedItem{}})
	}

	ctx, cancel := context.WithTimeout(context.Background(), sharedListRequestTimeout)
	defer cancel()

	res, err := listSharedForRemote(
		ctx,
		mem,
		baseRemote,
		remoteType,
		strings.TrimSpace(folderID),
		strings.TrimSpace(remoteDriveID),
		strings.TrimSpace(folderPath),
	)
	if err != nil {
		return ResponseError(err)
	}
	return ResponseSuccess(res)
}

func listSharedForRemote(
	ctx context.Context,
	mem *MemoryStorage,
	remote, remoteType, folderID, remoteDriveID, folderPath string,
) (SharedListResponse, error) {
	var (
		res SharedListResponse
		err error
	)
	switch remoteType {
	case "drive":
		res, err = listDriveSharedItems(ctx, mem, remote, folderID, remoteDriveID, folderPath)
	case "onedrive":
		res, err = listOneDriveSharedItems(ctx, mem, remote, folderID, remoteDriveID, folderPath)
	case "dropbox":
		res, err = listDropboxSharedItems(ctx, mem, remote, remoteDriveID, folderPath)
	case "webdav":
		res, err = listNextcloudSharedItems(ctx, mem, remote, folderPath)
	case "mega":
		res, err = listMegaSharedItems(ctx, mem, remote, folderID, folderPath)
	case "pcloud":
		res, err = listPCloudSharedItems(ctx, mem, remote, folderID, folderPath)
	case "koofr":
		res, err = listKoofrSharedItems(ctx, mem, remote, remoteDriveID, folderPath)
	case "kdrive":
		res, err = listKDriveSharedItems(ctx, mem, remote, folderID, folderPath)
	case "box":
		res, err = listBoxSharedItems(ctx, mem, remote, folderID, folderPath)
	case "yandex":
		res, err = listYandexSharedItems(ctx, mem, remote, folderPath)
	case "seafile":
		res, err = listSeafileSharedItems(ctx, mem, remote, remoteDriveID, folderPath)
	case "google photos":
		res, err = listGooglePhotosSharedItems(ctx, remote, folderPath)
	default:
		return SharedListResponse{Items: []SharedItem{}}, nil
	}
	if err != nil {
		return SharedListResponse{}, err
	}
	for i := range res.Items {
		res.Items[i].CanDownload = sharedItemSupportsDownload(res.Items[i])
	}
	return res, nil
}

func escapeDriveQueryLiteral(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `'`, `\'`)
	return s
}

func listDriveSharedItems(
	ctx context.Context,
	mem *MemoryStorage,
	remote, folderID, remoteDriveID, parentPath string,
) (SharedListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("drive shared auth error: %w", err)
	}
	folderResourceKey := ""
	if strings.HasPrefix(remoteDriveID, driveResourceKeyPrefix) {
		folderResourceKey = strings.TrimSpace(strings.TrimPrefix(remoteDriveID, driveResourceKeyPrefix))
	}
	if folderID != "" && !isValidCloudResourceID(folderID) {
		return SharedListResponse{}, fmt.Errorf("invalid Google Drive folder ID")
	}
	if folderResourceKey != "" && !isValidHeaderToken(folderResourceKey) {
		return SharedListResponse{}, fmt.Errorf("invalid Google Drive resource key")
	}

	var q string
	var orderBy string
	if folderID == "" {
		q = "sharedWithMe=true and trashed=false"
		orderBy = "sharedWithMeTime desc,name"
	} else {
		q = fmt.Sprintf("'%s' in parents and trashed=false", escapeDriveQueryLiteral(folderID))
		orderBy = "folder,name"
	}

	const fields = "nextPageToken,files(id,name,mimeType,size,modifiedTime,sharedWithMeTime,webViewLink,resourceKey,sharingUser(displayName,emailAddress),owners(displayName,emailAddress),capabilities(canEdit),shortcutDetails(targetId,targetMimeType,targetResourceKey))"
	items := make([]SharedItem, 0)
	pageToken := ""
	cleanParent := strings.Trim(parentPath, "/")

	for len(items) < sharedMaxItemsPerFolder {
		params := url.Values{}
		params.Set("q", q)
		params.Set("fields", fields)
		params.Set("pageSize", "100")
		params.Set("orderBy", orderBy)
		params.Set("supportsAllDrives", "true")
		params.Set("includeItemsFromAllDrives", "true")
		if pageToken != "" {
			params.Set("pageToken", pageToken)
		}

		reqURL := fmt.Sprintf("%s/drive/v3/files?%s", strings.TrimRight(driveAPIBaseURL, "/"), params.Encode())
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
		if err != nil {
			return SharedListResponse{}, err
		}
		if folderID != "" && folderResourceKey != "" {
			req.Header.Set("X-Goog-Drive-Resource-Keys", folderID+"/"+folderResourceKey)
		}
		resp, err := client.Do(req)
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("drive shared list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
		resp.Body.Close()
		if readErr != nil {
			return SharedListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return SharedListResponse{}, fmt.Errorf("drive shared list HTTP %d", resp.StatusCode)
		}

		var page struct {
			NextPageToken string `json:"nextPageToken"`
			Files         []struct {
				ID               string `json:"id"`
				Name             string `json:"name"`
				MimeType         string `json:"mimeType"`
				Size             string `json:"size"`
				ModifiedTime     string `json:"modifiedTime"`
				SharedWithMeTime string `json:"sharedWithMeTime"`
				WebViewLink      string `json:"webViewLink"`
				ResourceKey      string `json:"resourceKey"`
				SharingUser      *struct {
					DisplayName  string `json:"displayName"`
					EmailAddress string `json:"emailAddress"`
				} `json:"sharingUser"`
				Owners []struct {
					DisplayName  string `json:"displayName"`
					EmailAddress string `json:"emailAddress"`
				} `json:"owners"`
				Capabilities *struct {
					CanEdit bool `json:"canEdit"`
				} `json:"capabilities"`
				ShortcutDetails *struct {
					TargetID          string `json:"targetId"`
					TargetMimeType    string `json:"targetMimeType"`
					TargetResourceKey string `json:"targetResourceKey"`
				} `json:"shortcutDetails"`
			} `json:"files"`
		}
		if err := json.Unmarshal(body, &page); err != nil {
			return SharedListResponse{}, fmt.Errorf("failed to decode drive shared list: %w", err)
		}

		for _, f := range page.Files {
			effID := f.ID
			effMime := f.MimeType
			effResKey := strings.TrimSpace(f.ResourceKey)
			if strings.EqualFold(f.MimeType, "application/vnd.google-apps.shortcut") &&
				f.ShortcutDetails != nil && strings.TrimSpace(f.ShortcutDetails.TargetID) != "" {
				effID = strings.TrimSpace(f.ShortcutDetails.TargetID)
				if strings.TrimSpace(f.ShortcutDetails.TargetMimeType) != "" {
					effMime = strings.TrimSpace(f.ShortcutDetails.TargetMimeType)
				}
				if strings.TrimSpace(f.ShortcutDetails.TargetResourceKey) != "" {
					effResKey = strings.TrimSpace(f.ShortcutDetails.TargetResourceKey)
				}
			}
			effDriveID := ""
			if effResKey != "" {
				effDriveID = driveResourceKeyPrefix + effResKey
			}

			isDir := strings.EqualFold(effMime, "application/vnd.google-apps.folder")
			var size int64
			if f.Size != "" {
				if parsed, err := strconv.ParseInt(f.Size, 10, 64); err == nil {
					size = parsed
				}
			}

			sharedBy := ""
			sharedByEmail := ""
			if f.SharingUser != nil {
				sharedBy = strings.TrimSpace(f.SharingUser.DisplayName)
				sharedByEmail = strings.TrimSpace(f.SharingUser.EmailAddress)
			}
			if sharedBy == "" && len(f.Owners) > 0 {
				sharedBy = strings.TrimSpace(f.Owners[0].DisplayName)
				if sharedByEmail == "" {
					sharedByEmail = strings.TrimSpace(f.Owners[0].EmailAddress)
				}
			}
			if sharedBy == "" {
				sharedBy = sharedByEmail
			}

			canWrite := f.Capabilities != nil && f.Capabilities.CanEdit
			itemPath := f.Name
			if cleanParent != "" {
				itemPath = cleanParent + "/" + f.Name
			}

			items = append(items, SharedItem{
				Remote:            remote,
				RemoteType:        "drive",
				ID:                effID,
				RemoteDriveID:     effDriveID,
				Name:              f.Name,
				Path:              itemPath,
				IsDir:             isDir,
				Size:              size,
				ModTime:           f.ModifiedTime,
				SharedTime:        f.SharedWithMeTime,
				MimeType:          effMime,
				SharedBy:          sharedBy,
				SharedByEmail:     sharedByEmail,
				WebURL:            strings.TrimSpace(f.WebViewLink),
				CanWrite:          canWrite,
				IsMounted:         true,
				IsGoogleNativeDoc: isGoogleNativeDocMime(effMime),
				ResourceKey:       effResKey,
			})
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
		}

		if page.NextPageToken == "" || len(items) >= sharedMaxItemsPerFolder {
			break
		}
		pageToken = page.NextPageToken
	}

	return SharedListResponse{Items: items}, nil
}

func listOneDriveSharedItems(
	ctx context.Context,
	mem *MemoryStorage,
	remote, folderID, remoteDriveID, parentPath string,
) (SharedListResponse, error) {
	if folderID != "" && !isValidCloudResourceID(folderID) {
		return SharedListResponse{}, fmt.Errorf("invalid OneDrive folder ID")
	}
	if remoteDriveID != "" && !isValidCloudResourceID(remoteDriveID) {
		return SharedListResponse{}, fmt.Errorf("invalid OneDrive drive ID")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("onedrive shared auth error: %w", err)
	}

	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	var reqURL string
	if folderID == "" {
		reqURL = graphRoot + "/me/drive/sharedWithMe?allowexternal=true&$top=200"
	} else if remoteDriveID != "" {
		reqURL = fmt.Sprintf(
			"%s/drives/%s/items/%s/children?$top=200",
			graphRoot,
			url.PathEscape(remoteDriveID),
			url.PathEscape(folderID),
		)
	} else {
		reqURL = fmt.Sprintf(
			"%s/me/drive/items/%s/children?$top=200",
			graphRoot,
			url.PathEscape(folderID),
		)
	}

	items := make([]SharedItem, 0)
	cleanParent := strings.Trim(parentPath, "/")

	for reqURL != "" && len(items) < sharedMaxItemsPerFolder {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
		if err != nil {
			return SharedListResponse{}, err
		}
		resp, err := client.Do(req)
		if err != nil {
			return SharedListResponse{}, fmt.Errorf("onedrive shared list failed: %w", err)
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
		resp.Body.Close()
		if readErr != nil {
			return SharedListResponse{}, readErr
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return SharedListResponse{}, fmt.Errorf("onedrive shared list HTTP %d", resp.StatusCode)
		}

		type odIdentity struct {
			User *struct {
				DisplayName string `json:"displayName"`
				Email       string `json:"email"`
			} `json:"user"`
		}
		type odSharedFacet struct {
			SharedDateTime string      `json:"sharedDateTime"`
			SharedBy       *odIdentity `json:"sharedBy"`
			Owner          *odIdentity `json:"owner"`
		}
		type odItemCore struct {
			ID                   string `json:"id"`
			Name                 string `json:"name"`
			Size                 int64  `json:"size"`
			LastModifiedDateTime string `json:"lastModifiedDateTime"`
			WebURL               string `json:"webUrl"`
			File                 *struct {
				MimeType string `json:"mimeType"`
			} `json:"file"`
			Folder *struct {
				ChildCount int `json:"childCount"`
			} `json:"folder"`
			ParentReference *struct {
				DriveID string `json:"driveId"`
			} `json:"parentReference"`
			Shared *odSharedFacet `json:"shared"`
		}

		var page struct {
			NextLink string `json:"@odata.nextLink"`
			Value    []struct {
				odItemCore
				RemoteItem *odItemCore `json:"remoteItem"`
			} `json:"value"`
		}
		if err := json.Unmarshal(body, &page); err != nil {
			return SharedListResponse{}, fmt.Errorf("failed to decode onedrive shared list: %w", err)
		}

		for _, entry := range page.Value {
			effID := entry.ID
			effDriveID := remoteDriveID
			effName := entry.Name
			effSize := entry.Size
			effMod := entry.LastModifiedDateTime
			effWebURL := entry.WebURL
			effMime := ""
			if entry.File != nil {
				effMime = entry.File.MimeType
			}
			isDir := entry.Folder != nil
			sharedFacet := entry.Shared
			if entry.ParentReference != nil && strings.TrimSpace(entry.ParentReference.DriveID) != "" {
				effDriveID = strings.TrimSpace(entry.ParentReference.DriveID)
			}

			if ri := entry.RemoteItem; ri != nil {
				if strings.TrimSpace(ri.ID) != "" {
					effID = strings.TrimSpace(ri.ID)
				}
				if ri.ParentReference != nil && strings.TrimSpace(ri.ParentReference.DriveID) != "" {
					effDriveID = strings.TrimSpace(ri.ParentReference.DriveID)
				}
				if strings.TrimSpace(ri.Name) != "" {
					effName = ri.Name
				}
				if ri.Size > 0 {
					effSize = ri.Size
				}
				if strings.TrimSpace(ri.LastModifiedDateTime) != "" {
					effMod = ri.LastModifiedDateTime
				}
				if strings.TrimSpace(ri.WebURL) != "" {
					effWebURL = ri.WebURL
				}
				if ri.File != nil && ri.File.MimeType != "" {
					effMime = ri.File.MimeType
				}
				if ri.Folder != nil {
					isDir = true
				}
				if ri.Shared != nil {
					sharedFacet = ri.Shared
				}
			}

			if strings.TrimSpace(effName) == "" {
				continue
			}

			sharedBy := ""
			sharedByEmail := ""
			sharedTime := ""
			if sharedFacet != nil {
				sharedTime = sharedFacet.SharedDateTime
				if sharedFacet.SharedBy != nil && sharedFacet.SharedBy.User != nil {
					sharedBy = strings.TrimSpace(sharedFacet.SharedBy.User.DisplayName)
					sharedByEmail = strings.TrimSpace(sharedFacet.SharedBy.User.Email)
				}
				if sharedBy == "" && sharedFacet.Owner != nil && sharedFacet.Owner.User != nil {
					sharedBy = strings.TrimSpace(sharedFacet.Owner.User.DisplayName)
					if sharedByEmail == "" {
						sharedByEmail = strings.TrimSpace(sharedFacet.Owner.User.Email)
					}
				}
			}
			if sharedBy == "" {
				sharedBy = sharedByEmail
			}

			itemPath := effName
			if cleanParent != "" {
				itemPath = cleanParent + "/" + effName
			}

			items = append(items, SharedItem{
				Remote:        remote,
				RemoteType:    "onedrive",
				ID:            effID,
				RemoteDriveID: effDriveID,
				Name:          effName,
				Path:          itemPath,
				IsDir:         isDir,
				Size:          effSize,
				ModTime:       effMod,
				SharedTime:    sharedTime,
				MimeType:      effMime,
				SharedBy:      sharedBy,
				SharedByEmail: sharedByEmail,
				WebURL:        strings.TrimSpace(effWebURL),
				CanWrite:      false,
				IsMounted:     true,
			})
			if len(items) >= sharedMaxItemsPerFolder {
				break
			}
		}

		nextLink := strings.TrimSpace(page.NextLink)
		if nextLink == "" {
			reqURL = ""
		} else {
			validatedNext, nextErr := validateOneDriveNextLink(graphRoot, nextLink)
			if nextErr != nil {
				return SharedListResponse{}, nextErr
			}
			reqURL = validatedNext
		}
	}

	return SharedListResponse{Items: items}, nil
}

func validateOneDriveNextLink(graphRoot, rawNextLink string) (string, error) {
	baseParsed, err := url.Parse(strings.TrimSpace(graphRoot))
	if err != nil || baseParsed.Host == "" {
		return "", fmt.Errorf("invalid onedrive graph root")
	}
	nextParsed, err := url.Parse(strings.TrimSpace(rawNextLink))
	if err != nil || nextParsed.Host == "" {
		return "", fmt.Errorf("invalid onedrive @odata.nextLink")
	}
	baseScheme := strings.ToLower(baseParsed.Scheme)
	nextScheme := strings.ToLower(nextParsed.Scheme)
	if nextScheme != "https" && !(baseScheme == "http" && nextScheme == "http") {
		return "", fmt.Errorf("disallowed onedrive @odata.nextLink scheme %q", nextParsed.Scheme)
	}
	if !strings.EqualFold(nextParsed.Host, baseParsed.Host) {
		return "", fmt.Errorf("untrusted onedrive @odata.nextLink host %q", nextParsed.Host)
	}
	return nextParsed.String(), nil
}

func listRcloneSharedSubdir(ctx context.Context, remote, remoteType, folderPath string) (SharedListResponse, error) {
	f, listDir, _, err := resolveRemoteFsAndRelPath(ctx, remote, folderPath)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("failed to open shared folder %q: %w", folderPath, err)
	}
	items := make([]SharedItem, 0)
	opt := &operations.ListJSONOpt{
		Recurse:    false,
		NoMimeType: false,
	}
	cleanDir := strings.Trim(folderPath, "/")
	err = operations.ListJSON(ctx, f, listDir, opt, func(item *operations.ListJSONItem) error {
		modTime := ""
		if !item.ModTime.When.IsZero() {
			modTime = item.ModTime.When.Format(time.RFC3339)
		}
		itemPath := item.Path
		if cleanDir != "" && !strings.HasPrefix(itemPath, cleanDir+"/") && itemPath != cleanDir {
			itemPath = cleanDir + "/" + item.Path
		}
		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: remoteType,
			ID:         item.ID,
			Name:       item.Name,
			Path:       itemPath,
			IsDir:      item.IsDir,
			Size:       item.Size,
			ModTime:    modTime,
			MimeType:   item.MimeType,
			IsMounted:  true,
		})
		return nil
	})
	if err != nil {
		return SharedListResponse{}, err
	}
	return SharedListResponse{Items: items}, nil
}

func dropboxPostJSON(ctx context.Context, client *http.Client, endpoint string, payload interface{}) ([]byte, int, error) {
	rawBody, err := json.Marshal(payload)
	if err != nil {
		return nil, 0, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(rawBody))
	if err != nil {
		return nil, 0, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()
	data, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	return data, resp.StatusCode, readErr
}

func listDropboxSharedItems(
	ctx context.Context,
	mem *MemoryStorage,
	remote, sharedLinkOrDriveID, folderPath string,
) (SharedListResponse, error) {
	// If browsing an unmounted Dropbox shared folder link (e.g. opened from a pasted URL),
	// list its children via Dropbox's /2/files/list_folder endpoint with shared_link.url.
	if strings.HasPrefix(strings.ToLower(strings.TrimSpace(sharedLinkOrDriveID)), "https://") {
		return listDropboxSharedLinkFolder(ctx, mem, remote, strings.TrimSpace(sharedLinkOrDriveID), folderPath)
	}
	// Inside a mounted Dropbox shared folder, list contents via rclone directly.
	if strings.Trim(folderPath, "/") != "" {
		return listRcloneSharedSubdir(ctx, remote, "dropbox", folderPath)
	}

	client, err := buildOAuthRemoteClient(ctx, remote, mem, "dropbox", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("dropbox shared auth error: %w", err)
	}

	items := make([]SharedItem, 0)
	seen := make(map[string]struct{})
	warnings := make([]string, 0)
	apiBase := strings.TrimRight(dropboxAPIBaseURL, "/")

	// 1. Shared folders (mounted + mountable)
	folderBody, folderStatus, err := dropboxPostJSON(ctx, client, apiBase+"/2/sharing/list_folders", map[string]interface{}{
		"limit": 100,
	})
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("dropbox list_folders failed: %w", err)
	}
	if folderStatus == http.StatusBadRequest && strings.Contains(strings.ToLower(string(folderBody)), "missing_scope") {
		return SharedListResponse{
			Items:   []SharedItem{},
			Warning: "Dropbox account token does not include the 'sharing.read' scope. Reconnect Dropbox with sharing permissions to list shared items.",
		}, nil
	}
	if folderStatus >= 200 && folderStatus < 300 {
		var res struct {
			Entries []struct {
				SharedFolderID string `json:"shared_folder_id"`
				Name           string `json:"name"`
				PathLower      string `json:"path_lower"`
				PreviewURL     string `json:"preview_url"`
				TimeInvited    string `json:"time_invited"`
				AccessType     *struct {
					Tag string `json:".tag"`
				} `json:"access_type"`
			} `json:"entries"`
		}
		if json.Unmarshal(folderBody, &res) == nil {
			for _, e := range res.Entries {
				key := "dir:" + e.SharedFolderID
				if _, exists := seen[key]; exists {
					continue
				}
				seen[key] = struct{}{}
				mountedPath := strings.TrimLeft(strings.TrimSpace(e.PathLower), "/")
				isMounted := mountedPath != ""
				canWrite := e.AccessType != nil && (e.AccessType.Tag == "editor" || e.AccessType.Tag == "owner")
				items = append(items, SharedItem{
					Remote:     remote,
					RemoteType: "dropbox",
					ID:         e.SharedFolderID,
					Name:       e.Name,
					Path:       mountedPath,
					IsDir:      true,
					SharedTime: e.TimeInvited,
					WebURL:     strings.TrimSpace(e.PreviewURL),
					CanWrite:   canWrite,
					IsMounted:  isMounted,
				})
			}
		}
	} else {
		warnings = append(warnings, fmt.Sprintf("Dropbox shared folders HTTP %d", folderStatus))
	}

	// 2. Received individual shared files
	filesBody, filesStatus, err := dropboxPostJSON(ctx, client, apiBase+"/2/sharing/list_received_files", map[string]interface{}{
		"limit": 100,
	})
	if err != nil {
		if len(items) > 0 {
			return SharedListResponse{Items: items, Warning: err.Error()}, nil
		}
		return SharedListResponse{}, fmt.Errorf("dropbox list_received_files failed: %w", err)
	}
	if filesStatus == http.StatusBadRequest && strings.Contains(strings.ToLower(string(filesBody)), "missing_scope") {
		if len(items) == 0 {
			return SharedListResponse{
				Items:   []SharedItem{},
				Warning: "Dropbox account token does not include the 'sharing.read' scope. Reconnect Dropbox with sharing permissions to list shared items.",
			}, nil
		}
		warnings = append(warnings, "Dropbox token missing sharing.read for individual files")
	} else if filesStatus >= 200 && filesStatus < 300 {
		var res struct {
			Entries []struct {
				ID                string   `json:"id"`
				Name              string   `json:"name"`
				PathLower         string   `json:"path_lower"`
				PreviewURL        string   `json:"preview_url"`
				TimeInvited       string   `json:"time_invited"`
				OwnerDisplayNames []string `json:"owner_display_names"`
				AccessType        *struct {
					Tag string `json:".tag"`
				} `json:"access_type"`
			} `json:"entries"`
		}
		if json.Unmarshal(filesBody, &res) == nil {
			for _, e := range res.Entries {
				key := "file:" + e.ID
				if _, exists := seen[key]; exists {
					continue
				}
				seen[key] = struct{}{}
				mountedPath := strings.TrimLeft(strings.TrimSpace(e.PathLower), "/")
				isMounted := mountedPath != ""
				sharedBy := ""
				if len(e.OwnerDisplayNames) > 0 {
					sharedBy = strings.Join(e.OwnerDisplayNames, ", ")
				}
				canWrite := e.AccessType != nil && (e.AccessType.Tag == "editor" || e.AccessType.Tag == "owner")
				items = append(items, SharedItem{
					Remote:     remote,
					RemoteType: "dropbox",
					ID:         e.ID,
					Name:       e.Name,
					Path:       mountedPath,
					IsDir:      false,
					SharedTime: e.TimeInvited,
					SharedBy:   sharedBy,
					WebURL:     strings.TrimSpace(e.PreviewURL),
					CanWrite:   canWrite,
					IsMounted:  isMounted,
				})
			}
		}
	} else {
		warnings = append(warnings, fmt.Sprintf("Dropbox received files HTTP %d", filesStatus))
	}

	return SharedListResponse{
		Items:   items,
		Warning: strings.Join(warnings, "; "),
	}, nil
}

func listDropboxSharedLinkFolder(
	ctx context.Context,
	mem *MemoryStorage,
	remote, sharedLinkURL, subPath string,
) (SharedListResponse, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "dropbox", sharedListRequestTimeout)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("dropbox shared link auth error: %w", err)
	}
	apiBase := strings.TrimRight(dropboxAPIBaseURL, "/")
	cleanSub := strings.Trim(subPath, "/")
	apiPath := ""
	if cleanSub != "" {
		apiPath = "/" + cleanSub
	}

	body, status, err := dropboxPostJSON(ctx, client, apiBase+"/2/files/list_folder", map[string]interface{}{
		"path":        apiPath,
		"shared_link": map[string]string{"url": sharedLinkURL},
		"limit":       sharedMaxItemsPerFolder,
	})
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("dropbox shared folder list failed: %w", err)
	}
	if status < 200 || status >= 300 {
		return SharedListResponse{}, fmt.Errorf("dropbox shared folder list HTTP %d", status)
	}

	var res struct {
		Entries []struct {
			Tag            string `json:".tag"`
			ID             string `json:"id"`
			Name           string `json:"name"`
			Size           int64  `json:"size"`
			ServerModified string `json:"server_modified"`
		} `json:"entries"`
	}
	if err := json.Unmarshal(body, &res); err != nil {
		return SharedListResponse{}, fmt.Errorf("failed to decode dropbox shared folder: %w", err)
	}

	items := make([]SharedItem, 0, len(res.Entries))
	for _, e := range res.Entries {
		isDir := strings.EqualFold(e.Tag, "folder")
		entryPath := e.Name
		if cleanSub != "" {
			entryPath = cleanSub + "/" + e.Name
		}
		items = append(items, SharedItem{
			Remote:        remote,
			RemoteType:    "dropbox",
			ID:            e.ID,
			RemoteDriveID: sharedLinkURL,
			Name:          e.Name,
			Path:          entryPath,
			IsDir:         isDir,
			Size:          e.Size,
			ModTime:       e.ServerModified,
			WebURL:        sharedLinkURL,
			CanWrite:      false,
			IsMounted:     false,
		})
	}
	return SharedListResponse{Items: items}, nil
}

func buildNextcloudOCSSharesURL(rawRemoteURL string) (string, string, bool) {
	u, basePath, subRoot, ok := parseNextcloudWebdavURL(rawRemoteURL)
	if !ok {
		return "", "", false
	}
	ocsURL := *u
	ocsURL.Path = strings.TrimRight(basePath, "/") + "/ocs/v2.php/apps/files_sharing/api/v1/shares"
	q := url.Values{}
	q.Set("shared_with_me", "true")
	q.Set("format", "json")
	ocsURL.RawQuery = q.Encode()
	return ocsURL.String(), subRoot, true
}

func listNextcloudSharedItems(
	ctx context.Context,
	mem *MemoryStorage,
	remote, folderPath string,
) (SharedListResponse, error) {
	// Inside a Nextcloud shared folder, list via native WebDAV rclone remote.
	if strings.Trim(folderPath, "/") != "" {
		return listRcloneSharedSubdir(ctx, remote, "webdav", folderPath)
	}

	rawURL, _ := mem.GetValue(remote, "url")
	ocsURL, subRoot, ok := buildNextcloudOCSSharesURL(rawURL)
	if !ok {
		return SharedListResponse{Items: []SharedItem{}}, nil
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, ocsURL, nil)
	if err != nil {
		return SharedListResponse{}, err
	}
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainHTTPClient(sharedListRequestTimeout)
	resp, err := client.Do(req)
	if err != nil {
		return SharedListResponse{}, fmt.Errorf("nextcloud shared list failed: %w", err)
	}
	defer resp.Body.Close()
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	if readErr != nil {
		return SharedListResponse{}, readErr
	}
	if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
		return SharedListResponse{
			Items:   []SharedItem{},
			Warning: fmt.Sprintf("Nextcloud sharing API unavailable (HTTP %d)", resp.StatusCode),
		}, nil
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return SharedListResponse{}, fmt.Errorf("nextcloud shared list HTTP %d", resp.StatusCode)
	}

	var payload struct {
		OCS struct {
			Data []struct {
				ID               interface{} `json:"id"`
				ItemType         string      `json:"item_type"`
				Path             string      `json:"path"`
				MimeType         string      `json:"mimetype"`
				DisplaynameOwner string      `json:"displayname_owner"`
				UIDOwner         string      `json:"uid_owner"`
				STime            int64       `json:"stime"`
				Permissions      int         `json:"permissions"`
			} `json:"data"`
		} `json:"ocs"`
	}
	if err := json.Unmarshal(body, &payload); err != nil {
		return SharedListResponse{
			Items:   []SharedItem{},
			Warning: "Nextcloud server did not return valid OCS JSON for shared items",
		}, nil
	}

	items := make([]SharedItem, 0, len(payload.OCS.Data))
	seenPaths := make(map[string]struct{})
	for _, entry := range payload.OCS.Data {
		cleanPath := strings.TrimLeft(strings.TrimSpace(entry.Path), "/")
		if cleanPath == "" {
			continue
		}
		// If the configured WebDAV root is scoped to a subfolder, strip that prefix cleanly.
		if subRoot != "" {
			if cleanPath == subRoot {
				cleanPath = ""
			} else if strings.HasPrefix(cleanPath, subRoot+"/") {
				cleanPath = strings.TrimPrefix(cleanPath, subRoot+"/")
			} else {
				continue
			}
		}
		if cleanPath == "" {
			continue
		}
		if _, dup := seenPaths[cleanPath]; dup {
			continue
		}
		seenPaths[cleanPath] = struct{}{}

		name := path.Base(cleanPath)
		isDir := strings.EqualFold(entry.ItemType, "folder")
		sharedBy := strings.TrimSpace(entry.DisplaynameOwner)
		if sharedBy == "" {
			sharedBy = strings.TrimSpace(entry.UIDOwner)
		}
		sharedTime := ""
		if entry.STime > 0 {
			sharedTime = time.Unix(entry.STime, 0).UTC().Format(time.RFC3339)
		}
		// Nextcloud OCS permissions bitmask: 2 = update, 4 = create.
		canWrite := (entry.Permissions & 6) != 0

		items = append(items, SharedItem{
			Remote:     remote,
			RemoteType: "webdav",
			ID:         fmt.Sprintf("%v", entry.ID),
			Name:       name,
			Path:       cleanPath,
			IsDir:      isDir,
			SharedTime: sharedTime,
			ModTime:    sharedTime,
			MimeType:   entry.MimeType,
			SharedBy:   sharedBy,
			CanWrite:   canWrite,
			IsMounted:  true,
		})
	}

	return SharedListResponse{Items: items}, nil
}

// searchSharedRemote recursively traverses shared roots & subfolders for Global Search when
// the user selects a "__uc_shared__:<remote>" virtual source.
func searchSharedRemote(
	ctx context.Context,
	job *searchJob,
	baseRemote string,
	virtualRemoteKey string,
	filter *compiledSearchFilter,
	cancelJob context.CancelFunc,
) error {
	mem := getMemStorage()
	if mem == nil {
		return fmt.Errorf("remote %q not found", baseRemote)
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return fmt.Errorf("remote %q not found", baseRemote)
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))
	if !remoteSupportsSharedWithMe(mem, baseRemote, remoteType) {
		return nil
	}

	maxDepth := filter.maxDepth
	if maxDepth <= 0 {
		maxDepth = sharedSearchDefaultMaxDepth
	}

	type queueNode struct {
		folderID      string
		remoteDriveID string
		folderPath    string
		depth         int
	}
	queue := []queueNode{{depth: 0}}
	visitedDirs := 0
	seenFolders := make(map[string]struct{})

	for len(queue) > 0 {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		node := queue[0]
		queue = queue[1:]

		if visitedDirs >= sharedSearchMaxVisitedDirs {
			job.mu.Lock()
			job.warnings = append(job.warnings, fmt.Sprintf("%s: shared folder scan cap reached (%d folders)", baseRemote, sharedSearchMaxVisitedDirs))
			job.mu.Unlock()
			break
		}
		visitedDirs++

		listRes, err := listSharedForRemote(ctx, mem, baseRemote, remoteType, node.folderID, node.remoteDriveID, node.folderPath)
		if err != nil {
			if node.depth == 0 {
				return err
			}
			// Subfolder permission errors shouldn't fail the entire shared search.
			continue
		}
		if listRes.Warning != "" && node.depth == 0 {
			job.mu.Lock()
			job.warnings = append(job.warnings, fmt.Sprintf("%s: %s", baseRemote, listRes.Warning))
			job.mu.Unlock()
		}

		for _, item := range listRes.Items {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			if item.IsDir {
				atomic.AddInt64(&job.scannedDirs, 1)
			} else {
				atomic.AddInt64(&job.scannedFiles, 1)
			}

			fullPath := strings.Trim(item.Path, "/")
			if fullPath == "" {
				fullPath = item.Name
			}

			var parsedMod time.Time
			if item.ModTime != "" {
				if t, err := time.Parse(time.RFC3339, item.ModTime); err == nil {
					parsedMod = t
				}
			} else if item.SharedTime != "" {
				if t, err := time.Parse(time.RFC3339, item.SharedTime); err == nil {
					parsedMod = t
				}
			}

			if filter.matchesMeta(item.Name, item.IsDir, item.Size, parsedMod, fullPath, fullPath) {
				isMounted := item.IsMounted
				job.mu.Lock()
				if len(job.results) >= filter.maxResults {
					job.truncated = true
					job.mu.Unlock()
					cancelJob()
					return errMaxResultsReached
				}
				job.results = append(job.results, FileItem{
					Name:          item.Name,
					Path:          fullPath,
					IsDir:         item.IsDir,
					Size:          item.Size,
					ModTime:       item.ModTime,
					MimeType:      item.MimeType,
					ID:            item.ID,
					Remote:        virtualRemoteKey,
					RemoteDriveID: item.RemoteDriveID,
					WebURL:        item.WebURL,
					SharedBy:      item.SharedBy,
					CanWrite:      item.CanWrite,
					IsMounted:     &isMounted,
				})
				job.mu.Unlock()
			}

			if item.IsDir && node.depth < maxDepth {
				// Descend into browsable shared folders across all supported providers.
				canDescend := false
				nextFolderID := ""
				nextDriveID := item.RemoteDriveID
				nextPath := fullPath
				switch remoteType {
				case "drive", "onedrive", "mega", "pcloud", "kdrive", "box":
					canDescend = item.ID != ""
					nextFolderID = item.ID
				case "koofr", "seafile":
					canDescend = item.RemoteDriveID != ""
					nextPath = item.Path
				case "yandex", "google photos":
					canDescend = item.Path != ""
					nextPath = item.Path
				case "dropbox":
					if item.IsMounted && item.Path != "" {
						canDescend = true
						nextPath = item.Path
					} else if strings.HasPrefix(strings.ToLower(item.RemoteDriveID), "https://") {
						canDescend = true
						nextDriveID = item.RemoteDriveID
						nextPath = item.Path
					}
				case "webdav":
					canDescend = item.IsMounted && item.Path != ""
				}
				if canDescend {
					folderKey := nextDriveID + ":" + nextFolderID + ":" + nextPath
					if _, seen := seenFolders[folderKey]; !seen {
						seenFolders[folderKey] = struct{}{}
						queue = append(queue, queueNode{
							folderID:      nextFolderID,
							remoteDriveID: nextDriveID,
							folderPath:    nextPath,
							depth:         node.depth + 1,
						})
					}
				}
			}
		}
	}

	return nil
}

// GetWebOpenURLInternal returns the native provider web app URL (Google Docs/Drive webViewLink or
// Microsoft OneDrive/Office Online webUrl) without downloading any file bytes.
func GetWebOpenURLInternal(remote, filePath, fileID, remoteDriveID string) Response {
	baseRemote := stripSharedRemotePrefix(remote)
	if baseRemote == "" {
		return ResponseSuccess(WebOpenURLResult{})
	}
	if containsDotDotSegment(filePath) {
		return ResponseError(fmt.Errorf("invalid filePath %q: path traversal is not allowed", filePath))
	}

	mem := getMemStorage()
	if mem == nil {
		return ResponseSuccess(WebOpenURLResult{})
	}
	remoteType, ok := mem.GetValue(baseRemote, "type")
	if !ok {
		return ResponseSuccess(WebOpenURLResult{})
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))

	ctx, cancel := context.WithTimeout(context.Background(), thumbnailRequestTimeout)
	defer cancel()

	switch remoteType {
	case "drive":
		id := strings.TrimSpace(fileID)
		if id == "" && strings.TrimSpace(filePath) != "" {
			id = resolveObjectID(ctx, baseRemote, filePath)
		}
		if id == "" {
			return ResponseSuccess(WebOpenURLResult{})
		}
		if !isValidCloudResourceID(id) {
			return ResponseError(fmt.Errorf("invalid Google Drive file ID"))
		}
		client, err := buildOAuthRemoteClient(ctx, baseRemote, mem, "drive", thumbnailRequestTimeout)
		if err != nil {
			return ResponseError(err)
		}
		metaURL := fmt.Sprintf(
			"%s/drive/v3/files/%s?fields=webViewLink,mimeType&supportsAllDrives=true",
			strings.TrimRight(driveAPIBaseURL, "/"),
			url.PathEscape(id),
		)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, metaURL, nil)
		if err != nil {
			return ResponseError(err)
		}
		resp, err := client.Do(req)
		if err != nil {
			return ResponseError(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
			return ResponseSuccess(WebOpenURLResult{})
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return ResponseError(fmt.Errorf("drive webViewLink HTTP %d", resp.StatusCode))
		}
		data, err := readBoundedThumbnail(resp.Body, 64*1024)
		if err != nil {
			return ResponseError(err)
		}
		var meta struct {
			WebViewLink string `json:"webViewLink"`
			MimeType    string `json:"mimeType"`
		}
		if err := json.Unmarshal(data, &meta); err != nil {
			return ResponseError(err)
		}
		return ResponseSuccess(WebOpenURLResult{
			URL:      strings.TrimSpace(meta.WebViewLink),
			MimeType: strings.TrimSpace(meta.MimeType),
		})

	case "onedrive":
		client, err := buildOAuthRemoteClient(ctx, baseRemote, mem, "onedrive", thumbnailRequestTimeout)
		if err != nil {
			return ResponseError(err)
		}
		graphRoot := resolveOneDriveGraphRoot(mem, baseRemote)
		itemID := strings.TrimSpace(fileID)
		driveID := strings.TrimSpace(remoteDriveID)
		if idx := strings.Index(itemID, "#"); idx > 0 && idx < len(itemID)-1 {
			if driveID == "" {
				driveID = itemID[:idx]
			}
			itemID = itemID[idx+1:]
		}
		if driveID == "" {
			cfgDriveID, _ := mem.GetValue(baseRemote, "drive_id")
			driveID = strings.TrimSpace(cfgDriveID)
		}
		if itemID != "" && !isValidCloudResourceID(itemID) {
			return ResponseError(fmt.Errorf("invalid OneDrive item ID"))
		}
		if driveID != "" && !isValidCloudResourceID(driveID) {
			return ResponseError(fmt.Errorf("invalid OneDrive drive ID"))
		}

		var metaURL string
		if itemID != "" {
			if driveID != "" {
				metaURL = fmt.Sprintf(
					"%s/drives/%s/items/%s?$select=webUrl,file",
					graphRoot,
					url.PathEscape(driveID),
					url.PathEscape(itemID),
				)
			} else {
				metaURL = fmt.Sprintf(
					"%s/me/drive/items/%s?$select=webUrl,file",
					graphRoot,
					url.PathEscape(itemID),
				)
			}
		} else {
			cleanRel := strings.TrimLeft(sanitizeRelativePath(filePath), "/")
			if cleanRel == "" {
				return ResponseSuccess(WebOpenURLResult{})
			}
			escapedRel := escapeURLPathSegments(cleanRel)
			if driveID != "" {
				metaURL = fmt.Sprintf(
					"%s/drives/%s/root:/%s:?$select=webUrl,file",
					graphRoot,
					url.PathEscape(driveID),
					escapedRel,
				)
			} else {
				metaURL = fmt.Sprintf(
					"%s/me/drive/root:/%s:?$select=webUrl,file",
					graphRoot,
					escapedRel,
				)
			}
		}

		req, err := http.NewRequestWithContext(ctx, http.MethodGet, metaURL, nil)
		if err != nil {
			return ResponseError(err)
		}
		resp, err := client.Do(req)
		if err != nil {
			return ResponseError(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
			return ResponseSuccess(WebOpenURLResult{})
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return ResponseError(fmt.Errorf("onedrive webUrl HTTP %d", resp.StatusCode))
		}
		data, err := readBoundedThumbnail(resp.Body, 64*1024)
		if err != nil {
			return ResponseError(err)
		}
		var meta struct {
			WebURL string `json:"webUrl"`
			File   *struct {
				MimeType string `json:"mimeType"`
			} `json:"file"`
		}
		if err := json.Unmarshal(data, &meta); err != nil {
			return ResponseError(err)
		}
		mime := ""
		if meta.File != nil {
			mime = meta.File.MimeType
		}
		return ResponseSuccess(WebOpenURLResult{
			URL:      strings.TrimSpace(meta.WebURL),
			MimeType: strings.TrimSpace(mime),
		})

	default:
		return ResponseSuccess(WebOpenURLResult{})
	}
}

func escapeURLPathSegments(relPath string) string {
	parts := strings.Split(relPath, "/")
	for i, part := range parts {
		parts[i] = url.PathEscape(part)
	}
	return strings.Join(parts, "/")
}

type jobProgressReader struct {
	r          io.Reader
	job        *TransferJob
	start      time.Time
	lastUpdate time.Time
	readBytes  int64
}

func (p *jobProgressReader) Read(buf []byte) (int, error) {
	n, err := p.r.Read(buf)
	if n > 0 {
		p.readBytes += int64(n)
		now := time.Now()
		if now.Sub(p.lastUpdate) >= 150*time.Millisecond || err == io.EOF {
			p.lastUpdate = now
			elapsed := now.Sub(p.start).Seconds()
			var speed float64
			if elapsed > 0.05 {
				speed = float64(p.readBytes) / elapsed
			}
			globalTransferManager.mu.Lock()
			p.job.Bytes = p.readBytes
			if p.job.TotalBytes > 0 {
				pct := int((p.readBytes * 100) / p.job.TotalBytes)
				if pct > 100 {
					pct = 100
				}
				p.job.Percentage = pct
				if speed > 0 && p.job.TotalBytes > p.readBytes {
					p.job.ETA = int64(float64(p.job.TotalBytes-p.readBytes) / speed)
				}
			}
			p.job.Speed = speed
			globalTransferManager.mu.Unlock()
		}
	}
	return n, err
}

func openHTTPStreamWithCleanRedirect(
	ctx context.Context,
	client *http.Client,
	targetURL string,
	extraHeaders map[string]string,
) (*http.Response, error) {
	initialParsed, err := url.Parse(strings.TrimSpace(targetURL))
	if err != nil || initialParsed.Host == "" {
		return nil, fmt.Errorf("invalid shared download URL")
	}
	initialScheme := strings.ToLower(initialParsed.Scheme)
	if initialScheme != "http" && initialScheme != "https" {
		return nil, fmt.Errorf("unsupported shared download scheme %q", initialParsed.Scheme)
	}

	curURL := initialParsed.String()
	curClient := client
	initialHost := initialParsed.Host

	for hop := 0; hop <= 5; hop++ {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, curURL, nil)
		if err != nil {
			return nil, err
		}
		if hop == 0 {
			for k, v := range extraHeaders {
				req.Header.Set(k, v)
			}
		}
		resp, err := curClient.Do(req)
		if err != nil {
			return nil, err
		}
		if resp.StatusCode == http.StatusMovedPermanently ||
			resp.StatusCode == http.StatusFound ||
			resp.StatusCode == http.StatusSeeOther ||
			resp.StatusCode == http.StatusTemporaryRedirect ||
			resp.StatusCode == http.StatusPermanentRedirect {
			loc := strings.TrimSpace(resp.Header.Get("Location"))
			_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
			resp.Body.Close()
			if loc == "" {
				return nil, fmt.Errorf("empty redirect location (HTTP %d)", resp.StatusCode)
			}
			nextParsed, parseErr := req.URL.Parse(loc)
			if parseErr != nil {
				return nil, parseErr
			}
			nextScheme := strings.ToLower(nextParsed.Scheme)
			if nextScheme != "http" && nextScheme != "https" {
				return nil, fmt.Errorf("disallowed redirect scheme %q", nextParsed.Scheme)
			}
			if initialScheme == "https" && nextScheme != "https" {
				return nil, errors.New("refused HTTPS to HTTP redirect downgrade")
			}
			if !strings.EqualFold(nextParsed.Host, initialHost) || !strings.EqualFold(nextScheme, initialScheme) {
				curClient = newPlainHTTPClient(0)
			}
			curURL = nextParsed.String()
			continue
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
			resp.Body.Close()
			return nil, fmt.Errorf("shared file download HTTP %d", resp.StatusCode)
		}
		return resp, nil
	}

	return nil, errors.New("stopped after 5 redirects")
}

// StartSharedTransferInternal starts an asynchronous, cancellable, progress-tracked download or
// cloud-to-cloud copy of a shared file inside globalTransferManager.
func StartSharedTransferInternal(requestJson string) Response {
	var req SharedTransferRequest
	if err := json.Unmarshal([]byte(strings.TrimSpace(requestJson)), &req); err != nil {
		return ResponseError(fmt.Errorf("invalid shared transfer request JSON: %w", err))
	}

	baseRemote := stripSharedRemotePrefix(req.Remote)
	dstRemote := strings.TrimSpace(req.DstRemote)
	dstPath := strings.TrimSpace(req.DstPath)

	if baseRemote == "" {
		return ResponseError(fmt.Errorf("remote must not be empty"))
	}
	if dstPath == "" {
		return ResponseError(fmt.Errorf("dst_path must not be empty"))
	}
	if containsDotDotSegment(req.ItemPath) {
		return ResponseError(fmt.Errorf("invalid item_path: path traversal is not allowed"))
	}
	if containsDotDotSegment(dstPath) {
		return ResponseError(fmt.Errorf("invalid dst_path: path traversal is not allowed"))
	}

	mem := getMemStorage()
	if mem == nil {
		return ResponseError(fmt.Errorf("remote %q not found", baseRemote))
	}
	remoteType := strings.ToLower(strings.TrimSpace(req.RemoteType))
	if remoteType == "" {
		if t, ok := mem.GetValue(baseRemote, "type"); ok {
			remoteType = strings.ToLower(strings.TrimSpace(t))
		}
	}

	// For mounted Nextcloud/Dropbox/Yandex/Google Photos files, delegate directly to StartTransferInternal!
	if (remoteType == "webdav" ||
		remoteType == "google photos" ||
		(remoteType == "yandex" && req.IsMounted) ||
		(remoteType == "dropbox" && req.IsMounted)) &&
		strings.TrimSpace(req.ItemPath) != "" {
		return StartTransferInternal(baseRemote, req.ItemPath, dstRemote, dstPath, false)
	}

	isDropboxSharedLink := remoteType == "dropbox" && !req.IsMounted && strings.TrimSpace(req.WebURL) != ""
	switch remoteType {
	case "drive", "onedrive", "mega", "pcloud", "kdrive", "box":
		if strings.TrimSpace(req.ItemID) == "" {
			return ResponseError(fmt.Errorf("item_id is required for shared transfer on %s", remoteType))
		}
	case "koofr", "seafile":
		if strings.TrimSpace(req.RemoteDriveID) == "" || strings.TrimSpace(req.ItemPath) == "" {
			return ResponseError(fmt.Errorf("remote_drive_id and item_path are required for shared transfer on %s", remoteType))
		}
	case "dropbox":
		if !isDropboxSharedLink {
			return ResponseError(fmt.Errorf("direct download is not supported for this shared item; open it in browser instead"))
		}
	default:
		return ResponseError(fmt.Errorf("direct download is not supported for this shared item; open it in browser instead"))
	}
	if remoteType == "drive" && isGoogleNativeDocMime(req.MimeType) && !isExportableGoogleNativeDocMime(req.MimeType) {
		return ResponseError(fmt.Errorf("this Google Workspace item cannot be exported; open it in browser instead"))
	}

	jobID := fmt.Sprintf("job_%d_%d", time.Now().UnixMilli(), atomic.AddInt64(&globalTransferManager.counter, 1))
	ctx, cancel := context.WithCancel(context.Background())

	displaySrc := strings.TrimSpace(req.ItemPath)
	if displaySrc == "" {
		displaySrc = strings.TrimSpace(req.ItemName)
	}

	job := &TransferJob{
		ID:         jobID,
		SrcRemote:  sharedRemotePrefix + baseRemote,
		SrcPath:    displaySrc,
		DstRemote:  dstRemote,
		DstPath:    dstPath,
		IsMove:     false,
		Status:     "queued",
		TotalBytes: req.Size,
		TotalFiles: 1,
		StartTime:  time.Now().Format(time.RFC3339),
		cancel:     cancel,
	}

	globalTransferManager.mu.Lock()
	globalTransferManager.jobs[jobID] = job
	globalTransferManager.jobList = append(globalTransferManager.jobList, jobID)
	snapshot := cloneTransferJob(job)
	globalTransferManager.mu.Unlock()

	go func() {
		defer func() {
			if r := recover(); r != nil {
				globalTransferManager.mu.Lock()
				job.EndTime = time.Now().Format(time.RFC3339)
				job.cancel = nil
				job.Status = "failed"
				job.Error = fmt.Sprintf("panic: %v", r)
				evicted := pruneTerminalJobsLocked()
				globalTransferManager.mu.Unlock()
				for _, id := range evicted {
					deleteStatsGroup(id)
				}
			}
			cancel()
		}()
		globalTransferManager.mu.Lock()
		if ctx.Err() != nil || job.Status == "cancelled" {
			job.EndTime = time.Now().Format(time.RFC3339)
			job.cancel = nil
			job.Status = "cancelled"
			if job.Error == "" {
				job.Error = "cancelled"
			}
			evicted := pruneTerminalJobsLocked()
			globalTransferManager.mu.Unlock()
			for _, id := range evicted {
				deleteStatsGroup(id)
			}
			return
		}
		job.Status = "running"
		globalTransferManager.mu.Unlock()

		runErr := executeSharedStreamTransfer(ctx, mem, baseRemote, remoteType, req, job)

		var evicted []string
		globalTransferManager.mu.Lock()
		job.EndTime = time.Now().Format(time.RFC3339)
		job.cancel = nil
		if ctx.Err() != nil {
			job.Status = "cancelled"
			if job.Error == "" {
				job.Error = "cancelled"
			}
			evicted = pruneTerminalJobsLocked()
		} else if runErr != nil {
			job.Status = "failed"
			job.Error = runErr.Error()
			evicted = pruneTerminalJobsLocked()
		} else {
			job.Status = "completed"
			job.FilesTransferred = 1
			job.Percentage = 100
			if job.TotalBytes <= 0 && job.Bytes > 0 {
				job.TotalBytes = job.Bytes
			}
			evicted = pruneTerminalJobsLocked()
		}
		globalTransferManager.mu.Unlock()
		for _, id := range evicted {
			deleteStatsGroup(id)
		}
	}()

	return ResponseSuccess(snapshot)
}

func executeSharedStreamTransfer(
	ctx context.Context,
	mem *MemoryStorage,
	baseRemote, remoteType string,
	req SharedTransferRequest,
	job *TransferJob,
) error {
	var (
		streamBody    io.ReadCloser
		contentLength int64 = -1
		err           error
	)

	switch remoteType {
	case "mega":
		streamBody, contentLength, err = openMegaSharedStream(ctx, mem, baseRemote, req.ItemID)
		if err != nil {
			return err
		}
	case "koofr":
		streamBody, contentLength, err = openKoofrSharedStream(ctx, mem, baseRemote, req.RemoteDriveID, req.ItemPath)
		if err != nil {
			return err
		}
	case "pcloud":
		streamBody, contentLength, err = openPCloudSharedStream(ctx, mem, baseRemote, req.ItemID)
		if err != nil {
			return err
		}
	case "kdrive":
		streamBody, contentLength, err = openKDriveSharedStream(ctx, mem, baseRemote, req.ItemID)
		if err != nil {
			return err
		}
	case "box":
		streamBody, contentLength, err = openBoxSharedStream(ctx, mem, baseRemote, req.ItemID)
		if err != nil {
			return err
		}
	case "seafile":
		streamBody, contentLength, err = openSeafileSharedStream(ctx, mem, baseRemote, req.RemoteDriveID, req.ItemPath)
		if err != nil {
			return err
		}
	default:
		client, authErr := buildOAuthRemoteClient(ctx, baseRemote, mem, remoteType, 0)
		if authErr != nil {
			return fmt.Errorf("%s shared download auth error: %w", remoteType, authErr)
		}
		var resp *http.Response
		if remoteType == "dropbox" {
			sharedLinkURL := strings.TrimSpace(req.WebURL)
			if sharedLinkURL == "" {
				return fmt.Errorf("dropbox shared link URL is required")
			}
			argPayload := map[string]string{"url": sharedLinkURL}
			if strings.TrimSpace(req.RemoteDriveID) == sharedLinkURL && strings.TrimSpace(req.ItemPath) != "" {
				argPayload["path"] = "/" + strings.TrimLeft(sanitizeRelativePath(req.ItemPath), "/")
			}
			var argBuf bytes.Buffer
			enc := json.NewEncoder(&argBuf)
			enc.SetEscapeHTML(false)
			if marshalErr := enc.Encode(argPayload); marshalErr != nil {
				return marshalErr
			}
			endpoint := strings.TrimRight(dropboxContentAPIBaseURL, "/") + "/2/sharing/get_shared_link_file"
			dbxReq, reqErr := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, nil)
			if reqErr != nil {
				return reqErr
			}
			dbxReq.Header.Set("Dropbox-API-Arg", escapeDropboxHeaderJSON(strings.TrimSpace(argBuf.String())))
			dbxResp, doErr := client.Do(dbxReq)
			if doErr != nil {
				return fmt.Errorf("dropbox shared file download failed: %w", doErr)
			}
			if dbxResp.StatusCode < 200 || dbxResp.StatusCode >= 300 {
				_, _ = io.Copy(io.Discard, io.LimitReader(dbxResp.Body, 4096))
				dbxResp.Body.Close()
				return fmt.Errorf("dropbox shared file download HTTP %d", dbxResp.StatusCode)
			}
			resp = dbxResp
		} else {
			var downloadURL string
			var extraHeaders map[string]string
			switch remoteType {
			case "drive":
				itemID := strings.TrimSpace(req.ItemID)
				if !isValidCloudResourceID(itemID) {
					return fmt.Errorf("invalid Google Drive file ID")
				}
				resKey := strings.TrimSpace(req.ResourceKey)
				if resKey == "" && strings.HasPrefix(strings.TrimSpace(req.RemoteDriveID), driveResourceKeyPrefix) {
					resKey = strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(req.RemoteDriveID), driveResourceKeyPrefix))
				}
				if resKey != "" {
					if !isValidHeaderToken(resKey) {
						return fmt.Errorf("invalid Google Drive resource key")
					}
					extraHeaders = map[string]string{
						"X-Goog-Drive-Resource-Keys": itemID + "/" + resKey,
					}
				}
				if isGoogleNativeDocMime(req.MimeType) {
					if !isExportableGoogleNativeDocMime(req.MimeType) {
						return fmt.Errorf("this Google Workspace item cannot be exported; open it in browser instead")
					}
					exportMime, _ := googleDocExportSpec(req.MimeType)
					downloadURL = fmt.Sprintf(
						"%s/drive/v3/files/%s/export?mimeType=%s",
						strings.TrimRight(driveAPIBaseURL, "/"),
						url.PathEscape(itemID),
						url.QueryEscape(exportMime),
					)
				} else {
					downloadURL = fmt.Sprintf(
						"%s/drive/v3/files/%s?alt=media&supportsAllDrives=true",
						strings.TrimRight(driveAPIBaseURL, "/"),
						url.PathEscape(itemID),
					)
				}
			case "onedrive":
				graphRoot := resolveOneDriveGraphRoot(mem, baseRemote)
				driveID := strings.TrimSpace(req.RemoteDriveID)
				itemID := strings.TrimSpace(req.ItemID)
				if idx := strings.Index(itemID, "#"); idx > 0 && idx < len(itemID)-1 {
					if driveID == "" {
						driveID = itemID[:idx]
					}
					itemID = itemID[idx+1:]
				}
				if !isValidCloudResourceID(itemID) || (driveID != "" && !isValidCloudResourceID(driveID)) {
					return fmt.Errorf("invalid OneDrive drive or item ID")
				}
				if driveID != "" {
					downloadURL = fmt.Sprintf(
						"%s/drives/%s/items/%s/content",
						graphRoot,
						url.PathEscape(driveID),
						url.PathEscape(itemID),
					)
				} else {
					downloadURL = fmt.Sprintf(
						"%s/me/drive/items/%s/content",
						graphRoot,
						url.PathEscape(itemID),
					)
				}
			default:
				return fmt.Errorf("unsupported shared stream provider %q", remoteType)
			}

			resp, err = openHTTPStreamWithCleanRedirect(ctx, client, downloadURL, extraHeaders)
			if err != nil {
				return err
			}
		}
		streamBody = resp.Body
		contentLength = resp.ContentLength
	}
	defer streamBody.Close()

	if contentLength > 0 {
		globalTransferManager.mu.Lock()
		job.TotalBytes = contentLength
		globalTransferManager.mu.Unlock()
	}

	pr := &jobProgressReader{
		r:          streamBody,
		job:        job,
		start:      time.Now(),
		lastUpdate: time.Now(),
	}

	// Destination 1: Local file on device (preview cache, Downloads folder, or registered local mount).
	// Streaming directly avoids double-staging large files through os.TempDir().
	localTargetPath := ""
	dstRemoteTrimmed := strings.TrimSpace(req.DstRemote)
	if dstRemoteTrimmed == "" {
		localTargetPath = filepath.Clean(req.DstPath)
		if fi, statErr := os.Stat(localTargetPath); statErr == nil && fi.IsDir() {
			localTargetPath = filepath.Join(localTargetPath, safeSharedFileName(req.ItemName))
		}
	} else if isLocalRemote(dstRemoteTrimmed) {
		baseDir := filepath.Clean(getLocalBaseDir(dstRemoteTrimmed))
		dstDir, dstFileName := splitDestinationDirAndName(req.DstPath, req.ItemName)
		cleanRelDir := sanitizeRelativePath(dstDir)
		candidate := filepath.Clean(filepath.Join(baseDir, filepath.FromSlash(cleanRelDir), safeSharedFileName(dstFileName)))
		rel, relErr := filepath.Rel(baseDir, candidate)
		if relErr != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
			return fmt.Errorf("invalid destination path %q: escapes local mount root", req.DstPath)
		}
		localTargetPath = candidate
	}

	if localTargetPath != "" {
		if err := os.MkdirAll(filepath.Dir(localTargetPath), 0o750); err != nil {
			return fmt.Errorf("failed to create destination directory: %w", err)
		}
		tmpPath := fmt.Sprintf("%s.ucpart_%d", localTargetPath, time.Now().UnixNano())
		out, err := os.OpenFile(tmpPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0600)
		if err != nil {
			return fmt.Errorf("failed to create local file: %w", err)
		}
		written, copyErr := io.Copy(out, pr)
		closeErr := out.Close()
		if copyErr != nil || closeErr != nil {
			_ = os.Remove(tmpPath)
			if copyErr != nil {
				return copyErr
			}
			return closeErr
		}
		if err := os.Rename(tmpPath, localTargetPath); err != nil {
			_ = os.Remove(tmpPath)
			return err
		}
		globalTransferManager.mu.Lock()
		job.Bytes = written
		if job.TotalBytes <= 0 {
			job.TotalBytes = written
		}
		globalTransferManager.mu.Unlock()
		return nil
	}

	// Destination 2: Any connected cloud remote.
	// Stream directly when Content-Length is known or backend supports PutStream/Rcat,
	// falling back to a private staging dir only when size is unknown and PutStream is unavailable.
	dstDir, dstFileName := splitDestinationDirAndName(req.DstPath, req.ItemName)
	dstRel := dstFileName
	if dstDir != "" {
		dstRel = dstDir + "/" + dstFileName
	}
	fRoot, relPath, _, resolveErr := resolveRemoteFsAndRelPath(ctx, req.DstRemote, dstRel)
	var fdst fs.Fs
	remoteObjName := dstFileName
	if resolveErr == nil && fRoot != nil && relPath != "" {
		fdst = fRoot
		remoteObjName = relPath
	} else {
		dstTarget := makeFsTarget(req.DstRemote, dstDir)
		fdst, err = fs.NewFs(ctx, dstTarget)
		if err != nil {
			return fmt.Errorf("failed to open destination %q: %w", dstTarget, err)
		}
	}

	if contentLength >= 0 {
		objInfo := object.NewStaticObjectInfo(remoteObjName, time.Now(), contentLength, true, nil, fdst)
		if _, err := fdst.Put(ctx, pr, objInfo); err != nil {
			return fmt.Errorf("failed to upload to destination %q: %w", dstRel, err)
		}
		written := pr.readBytes
		globalTransferManager.mu.Lock()
		job.Bytes = written
		if job.TotalBytes <= 0 {
			job.TotalBytes = written
		}
		globalTransferManager.mu.Unlock()
		return nil
	}

	if fdst.Features().PutStream != nil {
		if _, err := operations.Rcat(ctx, fdst, remoteObjName, io.NopCloser(pr), time.Now(), nil); err != nil {
			return fmt.Errorf("failed to stream upload to destination %q: %w", dstRel, err)
		}
		written := pr.readBytes
		globalTransferManager.mu.Lock()
		job.Bytes = written
		if job.TotalBytes <= 0 {
			job.TotalBytes = written
		}
		globalTransferManager.mu.Unlock()
		return nil
	}

	stageDir, err := ensureSharedStagingDir()
	if err != nil {
		return fmt.Errorf("failed to prepare staging directory: %w", err)
	}
	tmpFile, err := os.CreateTemp(stageDir, "uc_shared_stage_*")
	if err != nil {
		return fmt.Errorf("failed to stage shared file: %w", err)
	}
	tmpPath := tmpFile.Name()
	defer os.Remove(tmpPath)

	written, copyErr := io.Copy(tmpFile, pr)
	if closeErr := tmpFile.Close(); copyErr != nil || closeErr != nil {
		if copyErr != nil {
			return copyErr
		}
		return closeErr
	}

	staged, err := os.Open(tmpPath)
	if err != nil {
		return err
	}
	defer staged.Close()

	objInfo := object.NewStaticObjectInfo(remoteObjName, time.Now(), written, true, nil, fdst)
	if _, err := fdst.Put(ctx, staged, objInfo); err != nil {
		return fmt.Errorf("failed to upload to destination %q: %w", dstRel, err)
	}
	globalTransferManager.mu.Lock()
	job.Bytes = written
	if job.TotalBytes <= 0 {
		job.TotalBytes = written
	}
	globalTransferManager.mu.Unlock()
	return nil
}

func isWindowsReservedDeviceName(name string) bool {
	stem := name
	if dot := strings.IndexByte(stem, '.'); dot >= 0 {
		stem = stem[:dot]
	}
	switch strings.ToUpper(stem) {
	case "CON", "PRN", "AUX", "NUL",
		"COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
		"LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9":
		return true
	}
	return false
}

func safeSharedFileName(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "shared_file"
	}
	base := filepath.Base(strings.ReplaceAll(trimmed, `\`, "/"))
	var b strings.Builder
	b.Grow(len(base))
	for _, r := range base {
		// Strip NTFS ADS separator, ASCII control chars, and Unicode BiDi override/isolate controls.
		if r == ':' || r < 0x20 || r == 0x7F || (r >= 0x202A && r <= 0x202E) || (r >= 0x2066 && r <= 0x2069) {
			continue
		}
		b.WriteRune(r)
	}
	cleaned := strings.TrimRight(b.String(), " .")
	if cleaned == "" || cleaned == "." || cleaned == ".." || cleaned == string(filepath.Separator) || cleaned == "/" {
		return "shared_file"
	}
	if isWindowsReservedDeviceName(cleaned) {
		cleaned = "_" + cleaned
	}
	return cleaned
}

func sharedStagingDirPath() string {
	if cacheDir, err := os.UserCacheDir(); err == nil && strings.TrimSpace(cacheDir) != "" {
		return filepath.Join(cacheDir, "dev.leonardobani.unifycloud", "shared_stage")
	}
	return filepath.Join(os.TempDir(), fmt.Sprintf("unifycloud_shared_stage_%s", currentUserSuffix()))
}

func ensureSharedStagingDir() (string, error) {
	return ensurePrivateDir(sharedStagingDirPath(), true)
}

func cleanupStaleSharedStagingFiles() {
	dir := sharedStagingDirPath()
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	cutoff := time.Now().Add(-24 * time.Hour)
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasPrefix(entry.Name(), "uc_shared_stage_") {
			continue
		}
		info, infoErr := entry.Info()
		if infoErr != nil || info.ModTime().Before(cutoff) {
			_ = os.Remove(filepath.Join(dir, entry.Name()))
		}
	}
}

func splitDestinationDirAndName(rawDstPath, fallbackName string) (string, string) {
	trimmed := strings.ReplaceAll(strings.TrimSpace(rawDstPath), `\`, "/")
	if trimmed == "" || strings.HasSuffix(trimmed, "/") {
		return strings.Trim(trimmed, "/"), safeSharedFileName(fallbackName)
	}
	dir, file := path.Split(strings.Trim(trimmed, "/"))
	dir = strings.Trim(dir, "/")
	if file == "" {
		file = safeSharedFileName(fallbackName)
	}
	return dir, safeSharedFileName(file)
}
