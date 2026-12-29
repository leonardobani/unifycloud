package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/rclone/rclone/fs/config"
)

const (
	cloudLinkResolveTimeout = 20 * time.Second
	driveResourceKeyPrefix  = "rk:"
)

// ResolveCloudLinkResult describes the outcome of resolving a user-supplied cloud URL
// against connected remotes in MemoryStorage.
type ResolveCloudLinkResult struct {
	Provider     string      `json:"provider"`                // "drive", "onedrive", "dropbox", "webdav", or "unknown"
	Kind         string      `json:"kind"`                    // "shared_item", "native_folder", "error"
	ErrorCode    string      `json:"error_code,omitempty"`    // "invalid_url", "unsupported_url", "no_matching_account", "access_denied", "not_found", "network_error"
	ErrorMessage string      `json:"error_message,omitempty"`
	Remote       string      `json:"remote,omitempty"`
	NativePath   string      `json:"native_path,omitempty"`
	Item         *SharedItem `json:"item,omitempty"`
	ResourceKey  string      `json:"resource_key,omitempty"`
}

var (
	driveIDTokenRe    = regexp.MustCompile(`^[A-Za-z0-9_-]{8,128}$`)
	driveResKeyRe     = regexp.MustCompile(`^[A-Za-z0-9_-]{4,128}$`)
	nextcloudFileIDRe = regexp.MustCompile(`^/f/([0-9]+)(?:/|$)`)
)

type parsedDriveLink struct {
	fileID      string
	resourceKey string
}

// parseGoogleDriveLink extracts a validated file/folder ID and optional resourcekey
// from Google Drive and Google Workspace URLs without making any network calls.
func parseGoogleDriveLink(u *url.URL) (parsedDriveLink, bool) {
	host := strings.ToLower(strings.TrimSpace(u.Hostname()))
	if host != "drive.google.com" && host != "docs.google.com" {
		return parsedDriveLink{}, false
	}

	rawSegments := strings.Split(strings.Trim(u.Path, "/"), "/")
	segments := make([]string, 0, len(rawSegments))
	for _, s := range rawSegments {
		if s != "" {
			segments = append(segments, s)
		}
	}

	// Strip optional /u/<digits>/ account index and /mobile/ segment for uniform matching.
	clean := make([]string, 0, len(segments))
	for i := 0; i < len(segments); i++ {
		if segments[i] == "u" && i+1 < len(segments) && isAllDigits(segments[i+1]) {
			i++
			continue
		}
		if segments[i] == "mobile" {
			continue
		}
		clean = append(clean, segments[i])
	}

	var candidateID string
	if host == "drive.google.com" {
		// /file/d/{id}/...
		if len(clean) >= 3 && clean[0] == "file" && clean[1] == "d" {
			candidateID = clean[2]
		} else if len(clean) >= 3 && clean[0] == "drive" && clean[1] == "folders" {
			// /drive/folders/{id}
			candidateID = clean[2]
		} else if len(clean) >= 2 && clean[0] == "folders" {
			candidateID = clean[1]
		} else if len(clean) >= 1 && (clean[0] == "open" || clean[0] == "uc" || clean[0] == "folderview") {
			candidateID = strings.TrimSpace(u.Query().Get("id"))
		} else if qID := strings.TrimSpace(u.Query().Get("id")); qID != "" {
			candidateID = qID
		}
	} else if host == "docs.google.com" {
		// Published-to-web URLs (/d/e/2PACX-...) are not Drive API file IDs.
		if len(clean) >= 3 && clean[1] == "d" && clean[2] == "e" {
			return parsedDriveLink{}, false
		}
		// /(document|spreadsheets|presentation|drawings|forms)/d/{id}/...
		if len(clean) >= 3 && clean[1] == "d" {
			switch clean[0] {
			case "document", "spreadsheets", "presentation", "drawings", "forms", "file":
				candidateID = clean[2]
			}
		}
	}

	candidateID = strings.TrimSpace(candidateID)
	if !driveIDTokenRe.MatchString(candidateID) {
		return parsedDriveLink{}, false
	}

	resKey := strings.TrimSpace(u.Query().Get("resourcekey"))
	if resKey != "" && !driveResKeyRe.MatchString(resKey) {
		resKey = ""
	}
	return parsedDriveLink{fileID: candidateID, resourceKey: resKey}, true
}

func isAllDigits(s string) bool {
	if s == "" {
		return false
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

func isOneDriveOrSharePointHost(host string) bool {
	h := strings.ToLower(strings.TrimSpace(host))
	return h == "1drv.ms" ||
		h == "onedrive.live.com" ||
		h == "www.onedrive.live.com" ||
		strings.HasSuffix(h, ".sharepoint.com") ||
		strings.HasSuffix(h, ".sharepoint-df.com")
}

func isDropboxLink(u *url.URL) bool {
	h := strings.ToLower(strings.TrimSpace(u.Hostname()))
	if h != "dropbox.com" && h != "www.dropbox.com" {
		return false
	}
	p := strings.ToLower(u.Path)
	return strings.HasPrefix(p, "/s/") ||
		strings.HasPrefix(p, "/sh/") ||
		strings.HasPrefix(p, "/scl/fi/") ||
		strings.HasPrefix(p, "/scl/fo/") ||
		strings.HasPrefix(p, "/home/")
}

// encodeOneDriveShareURL converts any OneDrive / 1drv.ms / SharePoint URL into Microsoft Graph's
// official `u!<base64url>` shareId format.
func encodeOneDriveShareURL(rawURL string) string {
	return "u!" + base64.RawURLEncoding.EncodeToString([]byte(rawURL))
}

func findRemotesByType(mem *MemoryStorage, remoteType, preferredRemote string) []string {
	if mem == nil {
		return nil
	}
	pref := stripSharedRemotePrefix(preferredRemote)
	out := make([]string, 0)
	seen := make(map[string]struct{})

	addIfMatches := func(name string) {
		if name == "" {
			return
		}
		if _, exists := seen[name]; exists {
			return
		}
		t, ok := mem.GetValue(name, "type")
		if !ok || !strings.EqualFold(strings.TrimSpace(t), remoteType) {
			return
		}
		seen[name] = struct{}{}
		out = append(out, name)
	}

	if pref != "" {
		addIfMatches(pref)
		return out
	}

	for _, r := range config.GetRemotes() {
		addIfMatches(r.Name)
	}
	return out
}

func findMatchingNextcloudRemotes(mem *MemoryStorage, targetURL *url.URL, preferredRemote string) []string {
	if mem == nil || targetURL == nil {
		return nil
	}
	targetHost := strings.ToLower(strings.TrimSpace(targetURL.Hostname()))
	targetScheme := strings.ToLower(strings.TrimSpace(targetURL.Scheme))
	if targetHost == "" {
		return nil
	}

	candidates := findRemotesByType(mem, "webdav", preferredRemote)
	matched := make([]string, 0, len(candidates))
	for _, rName := range candidates {
		if !isNextcloudOrOwnCloud(mem, rName) {
			continue
		}
		rawRemoteURL, ok := mem.GetValue(rName, "url")
		if !ok {
			continue
		}
		parsedRemote, _, _, ok := parseNextcloudWebdavURL(rawRemoteURL)
		if !ok {
			continue
		}
		remoteHost := strings.ToLower(strings.TrimSpace(parsedRemote.Hostname()))
		remoteScheme := strings.ToLower(strings.TrimSpace(parsedRemote.Scheme))
		if remoteHost == targetHost && (targetScheme == "https" || remoteScheme == targetScheme) {
			matched = append(matched, rName)
		}
	}
	return matched
}

// ResolveCloudLinkInternal validates and resolves a cloud URL from Google Drive/Workspace,
// Microsoft OneDrive/SharePoint, Dropbox, or a connected Nextcloud/ownCloud server.
func ResolveCloudLinkInternal(rawURL, preferredRemote string) Response {
	trimmed := strings.TrimSpace(rawURL)
	if trimmed == "" {
		return ResponseSuccess(ResolveCloudLinkResult{
			Provider:     "unknown",
			Kind:         "error",
			ErrorCode:    "invalid_url",
			ErrorMessage: "URL must not be empty",
		})
	}

	parsed, err := url.Parse(trimmed)
	if err != nil || parsed == nil || parsed.Host == "" {
		return ResponseSuccess(ResolveCloudLinkResult{
			Provider:     "unknown",
			Kind:         "error",
			ErrorCode:    "invalid_url",
			ErrorMessage: "Invalid URL format",
		})
	}
	scheme := strings.ToLower(strings.TrimSpace(parsed.Scheme))
	if scheme != "https" && scheme != "http" {
		return ResponseSuccess(ResolveCloudLinkResult{
			Provider:     "unknown",
			Kind:         "error",
			ErrorCode:    "invalid_url",
			ErrorMessage: "Only HTTP and HTTPS links are supported",
		})
	}

	mem := getMemStorage()
	ctx, cancel := context.WithTimeout(context.Background(), cloudLinkResolveTimeout)
	defer cancel()

	// 1. Google Drive / Google Workspace
	host := strings.ToLower(strings.TrimSpace(parsed.Hostname()))
	if host == "drive.google.com" || host == "docs.google.com" {
		info, ok := parseGoogleDriveLink(parsed)
		if !ok {
			return ResponseSuccess(ResolveCloudLinkResult{
				Provider:     "drive",
				Kind:         "error",
				ErrorCode:    "unsupported_url",
				ErrorMessage: "Could not extract a Google Drive file or folder ID from this link",
			})
		}
		return ResponseSuccess(resolveGoogleDriveLink(ctx, mem, info, preferredRemote))
	}

	// 2. Microsoft OneDrive / 1drv.ms / SharePoint
	if isOneDriveOrSharePointHost(host) {
		return ResponseSuccess(resolveOneDriveLink(ctx, mem, parsed, trimmed, preferredRemote))
	}

	// 3. Dropbox
	if isDropboxLink(parsed) {
		return ResponseSuccess(resolveDropboxLink(ctx, mem, trimmed, preferredRemote))
	}

	// 4. Connected Nextcloud / ownCloud (strictly host-matched to prevent credential leakage)
	if ncRemotes := findMatchingNextcloudRemotes(mem, parsed, preferredRemote); len(ncRemotes) > 0 {
		return ResponseSuccess(resolveNextcloudLink(ctx, mem, parsed, ncRemotes))
	}

	return ResponseSuccess(ResolveCloudLinkResult{
		Provider:     "unknown",
		Kind:         "error",
		ErrorCode:    "unsupported_url",
		ErrorMessage: "This link is not from a supported cloud provider",
	})
}

func resolveGoogleDriveLink(
	ctx context.Context,
	mem *MemoryStorage,
	info parsedDriveLink,
	preferredRemote string,
) ResolveCloudLinkResult {
	remotes := findRemotesByType(mem, "drive", preferredRemote)
	if len(remotes) == 0 {
		return ResolveCloudLinkResult{
			Provider:     "drive",
			Kind:         "error",
			ErrorCode:    "no_matching_account",
			ErrorMessage: "No Google Drive account is connected",
		}
	}

	var lastCode = "not_found"
	var lastErr = "Could not access this Google Drive link with any connected account"

	for _, remote := range remotes {
		item, statusCode, err := fetchDriveFileByID(ctx, mem, remote, info.fileID, info.resourceKey)
		if err == nil && item != nil {
			return ResolveCloudLinkResult{
				Provider:    "drive",
				Kind:        "shared_item",
				Remote:      remote,
				Item:        item,
				ResourceKey: info.resourceKey,
			}
		}
		if statusCode == http.StatusForbidden || statusCode == http.StatusUnauthorized {
			lastCode = "access_denied"
			lastErr = "Your connected Google Drive account does not have permission to access this link"
		} else if statusCode == http.StatusNotFound {
			if lastCode != "access_denied" {
				lastCode = "not_found"
				lastErr = "This Google Drive file or folder was not found or requires permission"
			}
		} else if err != nil {
			lastCode = "network_error"
			lastErr = err.Error()
		}
	}

	return ResolveCloudLinkResult{
		Provider:     "drive",
		Kind:         "error",
		ErrorCode:    lastCode,
		ErrorMessage: lastErr,
	}
}

func fetchDriveFileByID(
	ctx context.Context,
	mem *MemoryStorage,
	remote, fileID, resourceKey string,
) (*SharedItem, int, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "drive", cloudLinkResolveTimeout)
	if err != nil {
		return nil, 0, fmt.Errorf("drive auth error: %w", err)
	}

	const fields = "id,name,mimeType,size,modifiedTime,sharedWithMeTime,webViewLink,sharingUser(displayName,emailAddress),owners(displayName,emailAddress),capabilities(canEdit),shortcutDetails(targetId,targetMimeType,targetResourceKey)"
	metaURL := fmt.Sprintf(
		"%s/drive/v3/files/%s?fields=%s&supportsAllDrives=true",
		strings.TrimRight(driveAPIBaseURL, "/"),
		url.PathEscape(fileID),
		url.QueryEscape(fields),
	)

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, metaURL, nil)
	if err != nil {
		return nil, 0, err
	}
	if resourceKey != "" {
		req.Header.Set("X-Goog-Drive-Resource-Keys", fileID+"/"+resourceKey)
	}

	resp, err := client.Do(req)
	if err != nil {
		return nil, 0, fmt.Errorf("drive link lookup failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return nil, resp.StatusCode, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, resp.StatusCode, fmt.Errorf("drive link lookup HTTP %d", resp.StatusCode)
	}

	var f struct {
		ID               string `json:"id"`
		Name             string `json:"name"`
		MimeType         string `json:"mimeType"`
		Size             string `json:"size"`
		ModifiedTime     string `json:"modifiedTime"`
		SharedWithMeTime string `json:"sharedWithMeTime"`
		WebViewLink      string `json:"webViewLink"`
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
	}
	if err := json.Unmarshal(body, &f); err != nil {
		return nil, resp.StatusCode, fmt.Errorf("failed to decode drive file metadata: %w", err)
	}

	effID := strings.TrimSpace(f.ID)
	effMime := strings.TrimSpace(f.MimeType)
	effResKey := resourceKey
	if strings.EqualFold(effMime, "application/vnd.google-apps.shortcut") &&
		f.ShortcutDetails != nil && strings.TrimSpace(f.ShortcutDetails.TargetID) != "" {
		effID = strings.TrimSpace(f.ShortcutDetails.TargetID)
		if strings.TrimSpace(f.ShortcutDetails.TargetMimeType) != "" {
			effMime = strings.TrimSpace(f.ShortcutDetails.TargetMimeType)
		}
		if strings.TrimSpace(f.ShortcutDetails.TargetResourceKey) != "" {
			effResKey = strings.TrimSpace(f.ShortcutDetails.TargetResourceKey)
		}
	}

	isDir := strings.EqualFold(effMime, "application/vnd.google-apps.folder")
	var size int64
	if f.Size != "" {
		if parsedSize, parseErr := strconv.ParseInt(f.Size, 10, 64); parseErr == nil {
			size = parsedSize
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

	remoteDriveID := ""
	if effResKey != "" {
		remoteDriveID = driveResourceKeyPrefix + effResKey
	}

	item := &SharedItem{
		Remote:            remote,
		RemoteType:        "drive",
		ID:                effID,
		RemoteDriveID:     remoteDriveID,
		Name:              f.Name,
		Path:              f.Name,
		IsDir:             isDir,
		Size:              size,
		ModTime:           f.ModifiedTime,
		SharedTime:        f.SharedWithMeTime,
		MimeType:          effMime,
		SharedBy:          sharedBy,
		SharedByEmail:     sharedByEmail,
		WebURL:            strings.TrimSpace(f.WebViewLink),
		CanWrite:          f.Capabilities != nil && f.Capabilities.CanEdit,
		IsMounted:         false,
		IsGoogleNativeDoc: isGoogleNativeDocMime(effMime),
		ResourceKey:       effResKey,
	}
	return item, resp.StatusCode, nil
}

func resolveOneDriveLink(
	ctx context.Context,
	mem *MemoryStorage,
	parsed *url.URL,
	rawURL, preferredRemote string,
) ResolveCloudLinkResult {
	remotes := findRemotesByType(mem, "onedrive", preferredRemote)
	if len(remotes) == 0 {
		return ResolveCloudLinkResult{
			Provider:     "onedrive",
			Kind:         "error",
			ErrorCode:    "no_matching_account",
			ErrorMessage: "No Microsoft OneDrive account is connected",
		}
	}

	shareID := encodeOneDriveShareURL(rawURL)
	queryCID := strings.TrimSpace(parsed.Query().Get("cid"))
	queryItemID := strings.TrimSpace(parsed.Query().Get("id"))

	var lastCode = "not_found"
	var lastErr = "Could not access this OneDrive or SharePoint link with any connected account"

	for _, remote := range remotes {
		item, statusCode, err := fetchOneDriveByShareID(ctx, mem, remote, shareID, rawURL)
		if err == nil && item != nil {
			return ResolveCloudLinkResult{
				Provider: "onedrive",
				Kind:     "shared_item",
				Remote:   remote,
				Item:     item,
			}
		}

		// Fallback for onedrive.live.com/?cid=...&id=... links when /shares/u!... isn't accepted.
		if queryCID != "" && queryItemID != "" && isValidCloudResourceID(queryCID) && isValidCloudResourceID(queryItemID) {
			if fbItem, _, fbErr := fetchOneDriveDirectItem(ctx, mem, remote, queryCID, queryItemID, rawURL); fbErr == nil && fbItem != nil {
				return ResolveCloudLinkResult{
					Provider: "onedrive",
					Kind:     "shared_item",
					Remote:   remote,
					Item:     fbItem,
				}
			}
		}

		if statusCode == http.StatusForbidden || statusCode == http.StatusUnauthorized {
			lastCode = "access_denied"
			lastErr = "Your connected OneDrive account does not have permission to access this link"
		} else if statusCode == http.StatusNotFound || statusCode == http.StatusBadRequest {
			if lastCode != "access_denied" {
				lastCode = "not_found"
				lastErr = "This OneDrive or SharePoint link was not found or is no longer shared"
			}
		} else if err != nil {
			lastCode = "network_error"
			lastErr = err.Error()
		}
	}

	return ResolveCloudLinkResult{
		Provider:     "onedrive",
		Kind:         "error",
		ErrorCode:    lastCode,
		ErrorMessage: lastErr,
	}
}

func decodeOneDriveLinkItem(remote, fallbackWebURL string, body []byte) (*SharedItem, error) {
	var raw struct {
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
		CreatedBy *struct {
			User *struct {
				DisplayName string `json:"displayName"`
				Email       string `json:"email"`
			} `json:"user"`
		} `json:"createdBy"`
		RemoteItem *struct {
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
		} `json:"remoteItem"`
	}
	if err := json.Unmarshal(body, &raw); err != nil {
		return nil, fmt.Errorf("failed to decode OneDrive item: %w", err)
	}

	itemID := strings.TrimSpace(raw.ID)
	name := strings.TrimSpace(raw.Name)
	size := raw.Size
	modTime := raw.LastModifiedDateTime
	webURL := strings.TrimSpace(raw.WebURL)
	isDir := raw.Folder != nil
	mimeType := ""
	if raw.File != nil {
		mimeType = raw.File.MimeType
	}
	driveID := ""
	if raw.ParentReference != nil {
		driveID = strings.TrimSpace(raw.ParentReference.DriveID)
	}

	if raw.RemoteItem != nil && strings.TrimSpace(raw.RemoteItem.ID) != "" {
		itemID = strings.TrimSpace(raw.RemoteItem.ID)
		if strings.TrimSpace(raw.RemoteItem.Name) != "" {
			name = strings.TrimSpace(raw.RemoteItem.Name)
		}
		if raw.RemoteItem.Size > 0 {
			size = raw.RemoteItem.Size
		}
		if raw.RemoteItem.LastModifiedDateTime != "" {
			modTime = raw.RemoteItem.LastModifiedDateTime
		}
		if strings.TrimSpace(raw.RemoteItem.WebURL) != "" {
			webURL = strings.TrimSpace(raw.RemoteItem.WebURL)
		}
		if raw.RemoteItem.Folder != nil {
			isDir = true
		}
		if raw.RemoteItem.File != nil && raw.RemoteItem.File.MimeType != "" {
			mimeType = raw.RemoteItem.File.MimeType
		}
		if raw.RemoteItem.ParentReference != nil && strings.TrimSpace(raw.RemoteItem.ParentReference.DriveID) != "" {
			driveID = strings.TrimSpace(raw.RemoteItem.ParentReference.DriveID)
		}
	}

	if itemID == "" {
		return nil, fmt.Errorf("OneDrive returned empty item ID")
	}
	if name == "" {
		name = itemID
	}
	if webURL == "" {
		webURL = fallbackWebURL
	}

	sharedBy := ""
	sharedByEmail := ""
	if raw.CreatedBy != nil && raw.CreatedBy.User != nil {
		sharedBy = strings.TrimSpace(raw.CreatedBy.User.DisplayName)
		sharedByEmail = strings.TrimSpace(raw.CreatedBy.User.Email)
		if sharedBy == "" {
			sharedBy = sharedByEmail
		}
	}

	return &SharedItem{
		Remote:        remote,
		RemoteType:    "onedrive",
		ID:            itemID,
		RemoteDriveID: driveID,
		Name:          name,
		Path:          name,
		IsDir:         isDir,
		Size:          size,
		ModTime:       modTime,
		MimeType:      mimeType,
		SharedBy:      sharedBy,
		SharedByEmail: sharedByEmail,
		WebURL:        webURL,
		CanWrite:      false,
		IsMounted:     false,
	}, nil
}

func fetchOneDriveByShareID(
	ctx context.Context,
	mem *MemoryStorage,
	remote, shareID, fallbackWebURL string,
) (*SharedItem, int, error) {
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", cloudLinkResolveTimeout)
	if err != nil {
		return nil, 0, fmt.Errorf("onedrive auth error: %w", err)
	}
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	endpoint := fmt.Sprintf(
		"%s/shares/%s/driveItem?$select=id,name,size,file,folder,lastModifiedDateTime,webUrl,parentReference,createdBy,remoteItem",
		graphRoot,
		url.PathEscape(shareID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, 0, err
	}
	req.Header.Set("Prefer", "redeemSharingLinkIfNecessary")

	resp, err := client.Do(req)
	if err != nil {
		return nil, 0, fmt.Errorf("onedrive share lookup failed: %w", err)
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return nil, resp.StatusCode, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, resp.StatusCode, fmt.Errorf("onedrive share lookup HTTP %d", resp.StatusCode)
	}

	item, decErr := decodeOneDriveLinkItem(remote, fallbackWebURL, body)
	return item, resp.StatusCode, decErr
}

func fetchOneDriveDirectItem(
	ctx context.Context,
	mem *MemoryStorage,
	remote, driveID, itemID, fallbackWebURL string,
) (*SharedItem, int, error) {
	if !isValidCloudResourceID(driveID) || !isValidCloudResourceID(itemID) {
		return nil, http.StatusBadRequest, fmt.Errorf("invalid OneDrive drive or item ID")
	}
	client, err := buildOAuthRemoteClient(ctx, remote, mem, "onedrive", cloudLinkResolveTimeout)
	if err != nil {
		return nil, 0, err
	}
	graphRoot := resolveOneDriveGraphRoot(mem, remote)
	endpoint := fmt.Sprintf(
		"%s/drives/%s/items/%s?$select=id,name,size,file,folder,lastModifiedDateTime,webUrl,parentReference,createdBy,remoteItem",
		graphRoot,
		url.PathEscape(driveID),
		url.PathEscape(itemID),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, 0, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, 0, err
	}
	body, readErr := io.ReadAll(io.LimitReader(resp.Body, maxSharedMetadataPayloadSize))
	resp.Body.Close()
	if readErr != nil {
		return nil, resp.StatusCode, readErr
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, resp.StatusCode, fmt.Errorf("onedrive item lookup HTTP %d", resp.StatusCode)
	}
	item, decErr := decodeOneDriveLinkItem(remote, fallbackWebURL, body)
	if decErr == nil && item != nil && item.RemoteDriveID == "" {
		item.RemoteDriveID = driveID
	}
	return item, resp.StatusCode, decErr
}

func resolveDropboxLink(
	ctx context.Context,
	mem *MemoryStorage,
	rawURL, preferredRemote string,
) ResolveCloudLinkResult {
	remotes := findRemotesByType(mem, "dropbox", preferredRemote)
	if len(remotes) == 0 {
		return ResolveCloudLinkResult{
			Provider:     "dropbox",
			Kind:         "error",
			ErrorCode:    "no_matching_account",
			ErrorMessage: "No Dropbox account is connected",
		}
	}

	apiBase := strings.TrimRight(dropboxAPIBaseURL, "/")
	var lastCode = "not_found"
	var lastErr = "Could not resolve this Dropbox link with any connected account"

	for _, remote := range remotes {
		client, err := buildOAuthRemoteClient(ctx, remote, mem, "dropbox", cloudLinkResolveTimeout)
		if err != nil {
			lastCode = "network_error"
			lastErr = err.Error()
			continue
		}

		body, status, err := dropboxPostJSON(ctx, client, apiBase+"/2/sharing/get_shared_link_metadata", map[string]interface{}{
			"url": rawURL,
		})
		if err != nil {
			lastCode = "network_error"
			lastErr = err.Error()
			continue
		}
		if status >= 200 && status < 300 {
			var meta struct {
				Tag            string `json:".tag"`
				ID             string `json:"id"`
				Name           string `json:"name"`
				URL            string `json:"url"`
				PathLower      string `json:"path_lower"`
				Size           int64  `json:"size"`
				ServerModified string `json:"server_modified"`
			}
			if unmarshalErr := json.Unmarshal(body, &meta); unmarshalErr != nil {
				lastCode = "network_error"
				lastErr = unmarshalErr.Error()
				continue
			}

			isDir := strings.EqualFold(meta.Tag, "folder")
			mountedPath := strings.TrimLeft(strings.TrimSpace(meta.PathLower), "/")
			isMounted := mountedPath != ""
			linkURL := strings.TrimSpace(meta.URL)
			if linkURL == "" {
				linkURL = rawURL
			}

			// For unmounted Dropbox shared folders, store the shared link URL in RemoteDriveID
			// so ListSharedWithMeInternal can browse children via /2/files/list_folder!
			remoteDriveID := ""
			itemPath := mountedPath
			if !isMounted {
				if isDir {
					remoteDriveID = linkURL
					itemPath = ""
				} else {
					itemPath = meta.Name
				}
			}

			return ResolveCloudLinkResult{
				Provider: "dropbox",
				Kind:     "shared_item",
				Remote:   remote,
				Item: &SharedItem{
					Remote:        remote,
					RemoteType:    "dropbox",
					ID:            strings.TrimSpace(meta.ID),
					RemoteDriveID: remoteDriveID,
					Name:          meta.Name,
					Path:          itemPath,
					IsDir:         isDir,
					Size:          meta.Size,
					ModTime:       meta.ServerModified,
					WebURL:        linkURL,
					CanWrite:      false,
					IsMounted:     isMounted,
				},
			}
		}

		lowerBody := strings.ToLower(string(body))
		if status == http.StatusUnauthorized || status == http.StatusForbidden ||
			strings.Contains(lowerBody, "shared_link_access_denied") ||
			strings.Contains(lowerBody, "missing_scope") {
			lastCode = "access_denied"
			lastErr = "Dropbox account cannot access this link (or token lacks sharing permissions)"
		} else {
			if lastCode != "access_denied" {
				lastCode = "not_found"
				lastErr = fmt.Sprintf("Dropbox shared link lookup failed (HTTP %d)", status)
			}
		}
	}

	return ResolveCloudLinkResult{
		Provider:     "dropbox",
		Kind:         "error",
		ErrorCode:    lastCode,
		ErrorMessage: lastErr,
	}
}

func resolveNextcloudLink(
	ctx context.Context,
	mem *MemoryStorage,
	parsed *url.URL,
	remotes []string,
) ResolveCloudLinkResult {
	remote := remotes[0]
	cleanPath := strings.TrimSpace(parsed.Path)

	// Pattern 1: /apps/files/?dir=/Photos/2026 (or /index.php/apps/files/?dir=...)
	if strings.Contains(strings.ToLower(cleanPath), "/apps/files") {
		rawDir := strings.TrimSpace(parsed.Query().Get("dir"))
		if rawDir != "" && !containsDotDotSegment(rawDir) {
			normalized := strings.Trim(path.Clean("/"+rawDir), "/")
			return ResolveCloudLinkResult{
				Provider:   "webdav",
				Kind:       "native_folder",
				Remote:     remote,
				NativePath: normalized,
			}
		}
	}

	// Pattern 2: /f/<fileId> — check incoming OCS shares to see if this fileId is shared with the user.
	if m := nextcloudFileIDRe.FindStringSubmatch(cleanPath); len(m) == 2 {
		targetID := m[1]
		if res, err := listNextcloudSharedItems(ctx, mem, remote, ""); err == nil {
			for i := range res.Items {
				if res.Items[i].ID == targetID {
					matched := res.Items[i]
					return ResolveCloudLinkResult{
						Provider: "webdav",
						Kind:     "shared_item",
						Remote:   remote,
						Item:     &matched,
					}
				}
			}
		}
	}

	return ResolveCloudLinkResult{
		Provider:     "webdav",
		Kind:         "error",
		ErrorCode:    "unsupported_url",
		ErrorMessage: "Could not resolve this Nextcloud link directly; open it in your browser instead",
		Remote:       remote,
	}
}
