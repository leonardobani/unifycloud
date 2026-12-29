package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf16"

	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/config/obscure"
	"github.com/rclone/rclone/lib/oauthutil"
	"golang.org/x/oauth2/google"
)

const (
	// Hard upper bound on standard list/grid thumbnail payloads (maxSize <= 512).
	// Makes accidental full-size file downloads architecturally impossible.
	maxThumbnailResponseBytes = 512 * 1024 // 512 KB

	// Upper bound on screen-sized QuickPeek HD previews (maxSize > 512, up to 1600 px).
	maxQuickPeekResponseBytes = 2 * 1024 * 1024 // 2 MB

	// Maximum header range read when extracting embedded EXIF thumbnails on
	// protocols without server-side thumbnail APIs (S3, SFTP, generic WebDAV).
	maxExifRangeBytes = 64 * 1024 // 64 KB

	// Maximum size for fetching an already thumbnail-sized image on S3/SFTP/generic WebDAV.
	maxSmallImageBytes = 128 * 1024 // 128 KB

	defaultThumbnailMaxSize = 256
	minThumbnailMaxSize     = 64
	maxThumbnailMaxSize     = 1600
	thumbnailRequestTimeout = 12 * time.Second
)

// Package-level endpoints overridable in unit tests.
var (
	driveAPIBaseURL   = "https://www.googleapis.com"
	dropboxContentURL = "https://content.dropboxapi.com/2/files/get_thumbnail_v2"
	oneDriveGraphBase = map[string]string{
		"global": "https://graph.microsoft.com",
		"us":     "https://graph.microsoft.us",
		"de":     "https://graph.microsoft.de",
		"cn":     "https://microsoftgraph.chinacloudapi.cn",
	}
	oneDriveAuthBase = map[string]string{
		"global": "https://login.microsoftonline.com",
		"us":     "https://login.microsoftonline.us",
		"de":     "https://login.microsoftonline.de",
		"cn":     "https://login.chinacloudapi.cn",
	}
)

var googleThumbSizeSuffixRe = regexp.MustCompile(`=s\d+(-[a-zA-Z0-9-]+)?$`)

// ThumbnailResult describes the result of a zero-full-download thumbnail fetch.
type ThumbnailResult struct {
	BytesBase64 string `json:"bytes_base64,omitempty"`
	MimeType    string `json:"mime_type,omitempty"`
	Source      string `json:"source"`
}

// memoryConfigMapper adapts a single remote section inside MemoryStorage to rclone's configmap.Mapper.
type memoryConfigMapper struct {
	mem    *MemoryStorage
	remote string
}

func (m *memoryConfigMapper) Get(key string) (string, bool) {
	if m.mem == nil {
		return "", false
	}
	return m.mem.GetValue(m.remote, key)
}

func (m *memoryConfigMapper) Set(key, value string) {
	if m.mem == nil {
		return
	}
	m.mem.SetValueIfSectionExists(m.remote, key, value)
}

func clampThumbnailSize(maxSize int) int {
	if maxSize <= 0 {
		return defaultThumbnailMaxSize
	}
	if maxSize < minThumbnailMaxSize {
		return minThumbnailMaxSize
	}
	if maxSize > maxThumbnailMaxSize {
		return maxThumbnailMaxSize
	}
	return maxSize
}

func thumbnailResponseLimitForSize(maxSize int) int64 {
	if maxSize > 512 {
		return maxQuickPeekResponseBytes
	}
	return maxThumbnailResponseBytes
}

func stripAuthOnCrossHostRedirect(req *http.Request, via []*http.Request) error {
	if len(via) >= 5 {
		return errors.New("stopped after 5 redirects")
	}
	if len(via) > 0 && !strings.EqualFold(req.URL.Host, via[0].URL.Host) {
		req.Header.Del("Authorization")
	}
	return nil
}

var sharedPlainHTTPTransport = &http.Transport{
	Proxy: http.ProxyFromEnvironment,
	DialContext: (&net.Dialer{
		Timeout:   15 * time.Second,
		KeepAlive: 30 * time.Second,
	}).DialContext,
	ForceAttemptHTTP2:     true,
	MaxIdleConns:          64,
	MaxIdleConnsPerHost:   16,
	IdleConnTimeout:       90 * time.Second,
	TLSHandshakeTimeout:   10 * time.Second,
	ResponseHeaderTimeout: 30 * time.Second,
	ExpectContinueTimeout: 1 * time.Second,
}

func newPlainHTTPClient(timeout time.Duration) *http.Client {
	return &http.Client{
		Transport:     sharedPlainHTTPTransport,
		Timeout:       timeout,
		CheckRedirect: stripAuthOnCrossHostRedirect,
	}
}

func newPlainThumbnailHTTPClient() *http.Client {
	return newPlainHTTPClient(thumbnailRequestTimeout)
}

type oauthClientCacheKey struct {
	mem        *MemoryStorage
	remote     string
	remoteType string
}

var (
	oauthClientCacheMu sync.RWMutex
	oauthClientCache   = make(map[oauthClientCacheKey]http.RoundTripper)
)

func invalidateOAuthClientCache(remote string) {
	trimmed := strings.TrimSpace(remote)
	oauthClientCacheMu.Lock()
	for k := range oauthClientCache {
		if k.remote == trimmed {
			delete(oauthClientCache, k)
		}
	}
	oauthClientCacheMu.Unlock()
	invalidateProviderClientCache(trimmed)
}

func clearOAuthClientCache() {
	oauthClientCacheMu.Lock()
	oauthClientCache = make(map[oauthClientCacheKey]http.RoundTripper)
	oauthClientCacheMu.Unlock()
	clearProviderClientCaches()
}

type yandexOAuthTransport struct {
	base http.RoundTripper
}

func (t *yandexOAuthTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	cloned := req.Clone(req.Context())
	if auth := cloned.Header.Get("Authorization"); strings.HasPrefix(strings.ToLower(auth), "bearer ") {
		cloned.Header.Set("Authorization", "OAuth "+strings.TrimSpace(auth[len("bearer "):]))
	}
	base := t.base
	if base == nil {
		base = http.DefaultTransport
	}
	return base.RoundTrip(cloned)
}

func isValidPCloudHostname(raw string) bool {
	h := strings.ToLower(strings.TrimSpace(raw))
	if h == "" {
		return false
	}
	if h == "api.pcloud.com" || h == "eapi.pcloud.com" {
		return true
	}
	return strings.HasSuffix(h, ".pcloud.com") && !strings.ContainsAny(h, "/\\:@?# \t\r\n")
}

func buildOAuthRemoteClient(_ context.Context, remote string, mem *MemoryStorage, remoteType string, timeout time.Duration) (*http.Client, error) {
	key := oauthClientCacheKey{
		mem:        mem,
		remote:     strings.TrimSpace(remote),
		remoteType: strings.ToLower(strings.TrimSpace(remoteType)),
	}

	oauthClientCacheMu.RLock()
	cachedTransport := oauthClientCache[key]
	oauthClientCacheMu.RUnlock()

	if cachedTransport != nil {
		return &http.Client{
			Transport: cachedTransport,
			Timeout:   timeout,
			// Do not auto-follow redirects inside oauth2.Transport, because oauth2.Transport
			// re-attaches Authorization: Bearer on every hop (even cross-host CDN redirects).
			CheckRedirect: func(req *http.Request, via []*http.Request) error {
				return http.ErrUseLastResponse
			},
		}, nil
	}

	mapper := &memoryConfigMapper{mem: mem, remote: remote}
	var oauthCfg *oauthutil.Config

	switch key.remoteType {
	case "drive":
		oauthCfg = &oauthutil.Config{
			AuthURL:  google.Endpoint.AuthURL,
			TokenURL: google.Endpoint.TokenURL,
			Scopes:   []string{"https://www.googleapis.com/auth/drive"},
		}
	case "onedrive":
		region, _ := mapper.Get("region")
		region = strings.ToLower(strings.TrimSpace(region))
		authBase, ok := oneDriveAuthBase[region]
		if !ok {
			authBase = oneDriveAuthBase["global"]
		}
		oauthCfg = &oauthutil.Config{
			AuthURL:  authBase + "/common/oauth2/v2.0/authorize",
			TokenURL: authBase + "/common/oauth2/v2.0/token",
			Scopes:   []string{"Files.Read", "Files.ReadWrite", "Files.Read.All", "Files.ReadWrite.All", "Sites.Read.All", "offline_access"},
		}
	case "dropbox":
		oauthCfg = &oauthutil.Config{
			AuthURL:  "https://www.dropbox.com/oauth2/authorize",
			TokenURL: "https://api.dropboxapi.com/oauth2/token",
		}
	case "pcloud":
		host, _ := mapper.Get("hostname")
		host = strings.ToLower(strings.TrimSpace(host))
		if !isValidPCloudHostname(host) {
			host = "api.pcloud.com"
		}
		oauthCfg = &oauthutil.Config{
			AuthURL:      "https://my.pcloud.com/oauth2/authorize",
			TokenURL:     "https://" + host + "/oauth2_token",
			ClientID:     "DnONSzyJXpm",
			ClientSecret: obscure.MustReveal("ej1OIF39VOQQ0PXaSdK9ztkLw3tdLNscW2157TKNQdQKkICR4uU7aFg4eFM"),
		}
	case "box":
		oauthCfg = &oauthutil.Config{
			AuthURL:      "https://app.box.com/api/oauth2/authorize",
			TokenURL:     "https://app.box.com/api/oauth2/token",
			ClientID:     "d0374ba6pgmaguie02ge15sv1mllndho",
			ClientSecret: obscure.MustReveal("sYbJYm99WB8jzeaLPU0OPDMJKIkZvD2qOn3SyEMfiJr03RdtDt3xcZEIudRhbIDL"),
		}
	case "yandex":
		oauthCfg = &oauthutil.Config{
			AuthURL:      "https://oauth.yandex.com/authorize",
			TokenURL:     "https://oauth.yandex.com/token",
			ClientID:     "ac39b43b9eba4cae8ffb788c06d816a8",
			ClientSecret: obscure.MustReveal("EfyyNZ3YUEwXM5yAhi72G9YwKn2mkFrYwJNS7cY0TJAhFlX9K-uJFbGlpO-RYjrJ"),
		}
	case "kdrive":
		oauthCfg = &oauthutil.Config{
			AuthURL:  "https://login.infomaniak.com/authorize",
			TokenURL: "https://login.infomaniak.com/token",
			ClientID: "EB9BE55E-C6EA-43BB-8719-262EE2BAED0E",
		}
	case "putio":
		oauthCfg = &oauthutil.Config{
			AuthURL:      "https://api.put.io/v2/oauth2/authenticate",
			TokenURL:     "https://api.put.io/v2/oauth2/access_token",
			ClientID:     "4131",
			ClientSecret: obscure.MustReveal("cMwrjWVmrHZp3gf1ZpCrlyGAmPpB-YY5BbVnO1fj-G9evcd8"),
		}
	default:
		return nil, fmt.Errorf("unsupported oauth remote type %q", remoteType)
	}

	// Use context.Background() when initializing the reusable token source so a short
	// thumbnail deadline does not poison the cached transport for subsequent requests;
	// per-request deadlines are still enforced via http.NewRequestWithContext.
	baseClient := newPlainHTTPClient(0)
	if key.remoteType == "yandex" {
		baseClient.Transport = &yandexOAuthTransport{base: baseClient.Transport}
	}
	client, _, err := oauthutil.NewClientWithBaseClient(context.Background(), remote, mapper, oauthCfg, baseClient)
	if err != nil {
		return nil, err
	}

	transport := client.Transport
	if transport == nil {
		transport = http.DefaultTransport
	}

	oauthClientCacheMu.Lock()
	if existing := oauthClientCache[key]; existing != nil {
		transport = existing
	} else {
		oauthClientCache[key] = transport
	}
	oauthClientCacheMu.Unlock()

	return &http.Client{
		Transport: transport,
		Timeout:   timeout,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}, nil
}

func buildOAuthThumbnailClient(ctx context.Context, remote string, mem *MemoryStorage, remoteType string) (*http.Client, error) {
	return buildOAuthRemoteClient(ctx, remote, mem, remoteType, thumbnailRequestTimeout)
}

// detectImageMimeType validates magic bytes so non-image error bodies (HTML/JSON) are never returned.
func detectImageMimeType(data []byte) (string, bool) {
	if len(data) < 4 {
		return "", false
	}
	if len(data) >= 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF {
		return "image/jpeg", true
	}
	if len(data) >= 8 && bytes.Equal(data[:8], []byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A}) {
		return "image/png", true
	}
	if len(data) >= 6 && (string(data[:6]) == "GIF87a" || string(data[:6]) == "GIF89a") {
		return "image/gif", true
	}
	if len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP" {
		return "image/webp", true
	}
	if len(data) >= 2 && data[0] == 'B' && data[1] == 'M' {
		return "image/bmp", true
	}
	return "", false
}

func readBoundedThumbnail(r io.Reader, limit int64) ([]byte, error) {
	data, err := io.ReadAll(io.LimitReader(r, limit+1))
	if err != nil {
		return nil, err
	}
	if int64(len(data)) > limit {
		return nil, fmt.Errorf("thumbnail payload exceeded hard limit of %d bytes", limit)
	}
	return data, nil
}

func buildThumbnailResponse(data []byte, source string) Response {
	mimeType, ok := detectImageMimeType(data)
	if !ok {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	return ResponseSuccess(ThumbnailResult{
		BytesBase64: base64.StdEncoding.EncodeToString(data),
		MimeType:    mimeType,
		Source:      source,
	})
}

func resolveObjectID(ctx context.Context, remote, filePath string) string {
	fRoot, relPath, _, err := resolveRemoteFsAndRelPath(ctx, remote, filePath)
	if err != nil || relPath == "" {
		return ""
	}
	obj, err := fRoot.NewObject(ctx, relPath)
	if err != nil {
		return ""
	}
	if ider, ok := obj.(fs.IDer); ok {
		return strings.TrimSpace(ider.ID())
	}
	return ""
}

// GetThumbnailInternal fetches a lightweight thumbnail without ever downloading a full-size file.
func GetThumbnailInternal(remote, filePath, fileID string, maxSize int, allowRangeFallback bool) Response {
	trimmedRemote := stripSharedRemotePrefix(remote)
	if idx := strings.Index(trimmedRemote, ","); idx > 0 {
		trimmedRemote = strings.TrimSpace(trimmedRemote[:idx])
	}
	trimmedPath := strings.TrimSpace(filePath)
	trimmedID := strings.TrimSpace(fileID)
	size := clampThumbnailSize(maxSize)

	if trimmedRemote == "" || trimmedPath == "" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if containsDotDotSegment(trimmedPath) {
		return ResponseError(fmt.Errorf("invalid filePath %q: path traversal is not allowed", filePath))
	}

	mem := getMemStorage()
	if mem == nil {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	remoteType, ok := mem.GetValue(trimmedRemote, "type")
	if !ok {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	remoteType = strings.ToLower(strings.TrimSpace(remoteType))

	// Crypt vaults must never expose decrypted thumbnails via remote APIs or cache.
	if remoteType == "crypt" || remoteType == "local" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	ctx, cancel := context.WithTimeout(context.Background(), thumbnailRequestTimeout)
	defer cancel()

	switch remoteType {
	case "drive":
		return fetchDriveThumbnail(ctx, mem, trimmedRemote, trimmedPath, trimmedID, size)
	case "onedrive":
		return fetchOneDriveThumbnail(ctx, mem, trimmedRemote, trimmedPath, trimmedID, size)
	case "dropbox":
		return fetchDropboxThumbnail(ctx, mem, trimmedRemote, trimmedPath, trimmedID, size)
	case "webdav":
		if isNextcloudOrOwnCloud(mem, trimmedRemote) {
			resp := fetchNextcloudThumbnail(ctx, mem, trimmedRemote, trimmedPath, size)
			if resp.Success {
				if res, ok := resp.Data.(ThumbnailResult); ok && res.BytesBase64 != "" {
					return resp
				}
			}
			// If Nextcloud preview is disabled/unavailable and range fallback is allowed,
			// fall through to zero-full-download EXIF / tiny image check.
			if !allowRangeFallback {
				return resp
			}
		}
		if allowRangeFallback {
			return fetchRangeExifOrSmallImageThumbnail(ctx, trimmedRemote, trimmedPath)
		}
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	case "s3", "sftp":
		if allowRangeFallback {
			return fetchRangeExifOrSmallImageThumbnail(ctx, trimmedRemote, trimmedPath)
		}
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	default:
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
}

func adjustGoogleThumbnailSize(rawLink string, maxSize int) string {
	trimmed := strings.TrimSpace(rawLink)
	if trimmed == "" {
		return ""
	}
	if googleThumbSizeSuffixRe.MatchString(trimmed) {
		return googleThumbSizeSuffixRe.ReplaceAllString(trimmed, fmt.Sprintf("=s%d", maxSize))
	}
	return trimmed
}

func extractHostWithoutPort(rawHost string) string {
	h := strings.TrimSpace(rawHost)
	if host, _, err := net.SplitHostPort(h); err == nil {
		h = host
	}
	return strings.ToLower(strings.Trim(h, "[]"))
}

func isGoogleUserContentHost(rawHost string) bool {
	h := extractHostWithoutPort(rawHost)
	return h == "googleusercontent.com" || strings.HasSuffix(h, ".googleusercontent.com")
}

func isTrustedGoogleThumbnailHost(rawHost string) bool {
	h := extractHostWithoutPort(rawHost)
	return h == "googleusercontent.com" ||
		strings.HasSuffix(h, ".googleusercontent.com") ||
		h == "googleapis.com" ||
		strings.HasSuffix(h, ".googleapis.com") ||
		h == "google.com" ||
		strings.HasSuffix(h, ".google.com")
}

func validateGoogleThumbnailURL(rawThumbURL string) (*url.URL, bool) {
	parsed, err := url.Parse(strings.TrimSpace(rawThumbURL))
	if err != nil || parsed.Host == "" {
		return nil, false
	}
	scheme := strings.ToLower(parsed.Scheme)
	if scheme != "https" && scheme != "http" {
		return nil, false
	}
	driveBase, baseErr := url.Parse(strings.TrimSpace(driveAPIBaseURL))
	matchesTestBase := baseErr == nil && driveBase.Host != "" && strings.EqualFold(parsed.Host, driveBase.Host)
	if scheme == "http" && (!matchesTestBase || !strings.EqualFold(driveBase.Scheme, "http")) {
		return nil, false
	}
	if !isTrustedGoogleThumbnailHost(parsed.Host) && !matchesTestBase {
		return nil, false
	}
	return parsed, true
}

func fetchDriveThumbnail(ctx context.Context, mem *MemoryStorage, remote, filePath, fileID string, maxSize int) Response {
	id := fileID
	if id == "" {
		id = resolveObjectID(ctx, remote, filePath)
	}
	if id == "" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if !isValidCloudResourceID(id) {
		return ResponseError(fmt.Errorf("invalid Google Drive file ID"))
	}

	client, err := buildOAuthThumbnailClient(ctx, remote, mem, "drive")
	if err != nil {
		return ResponseError(fmt.Errorf("drive thumbnail auth error: %w", err))
	}

	metaURL := fmt.Sprintf(
		"%s/drive/v3/files/%s?fields=thumbnailLink,hasThumbnail&supportsAllDrives=true",
		strings.TrimRight(driveAPIBaseURL, "/"),
		url.PathEscape(id),
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, metaURL, nil)
	if err != nil {
		return ResponseError(err)
	}
	resp, err := client.Do(req)
	if err != nil {
		return ResponseError(fmt.Errorf("drive metadata fetch failed: %w", err))
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusForbidden {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return ResponseError(fmt.Errorf("drive metadata HTTP %d", resp.StatusCode))
	}

	metaBytes, err := readBoundedThumbnail(resp.Body, 64*1024)
	if err != nil {
		return ResponseError(err)
	}

	var meta struct {
		ThumbnailLink string `json:"thumbnailLink"`
		HasThumbnail  bool   `json:"hasThumbnail"`
	}
	if err := json.Unmarshal(metaBytes, &meta); err != nil {
		return ResponseError(err)
	}
	if strings.TrimSpace(meta.ThumbnailLink) == "" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	thumbURL := adjustGoogleThumbnailSize(meta.ThumbnailLink, maxSize)
	thumbParsed, allowed := validateGoogleThumbnailURL(thumbURL)
	if !allowed {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	var (
		imgBytes []byte
		status   int
	)
	responseLimit := thumbnailResponseLimitForSize(maxSize)
	if isGoogleUserContentHost(thumbParsed.Host) {
		// Signed *.googleusercontent.com CDN URLs do not require Authorization: Bearer;
		// try unauthenticated first to avoid leaking OAuth tokens and halve round-trips.
		plain := newPlainThumbnailHTTPClient()
		imgBytes, status, err = downloadThumbnailBytes(ctx, plain, thumbURL, responseLimit)
		if err == nil && status >= 200 && status < 300 {
			return buildThumbnailResponse(imgBytes, "drive")
		}
		if status == http.StatusUnauthorized || status == http.StatusForbidden {
			imgBytes, status, err = downloadThumbnailBytes(ctx, client, thumbURL, responseLimit)
			if err == nil && status >= 200 && status < 300 {
				return buildThumbnailResponse(imgBytes, "drive")
			}
		}
	} else {
		imgBytes, status, err = downloadThumbnailBytes(ctx, client, thumbURL, responseLimit)
		if err == nil && status >= 200 && status < 300 {
			return buildThumbnailResponse(imgBytes, "drive")
		}
		// Some Drive thumbnail endpoints reject an Authorization header; retry unsigned.
		if status == http.StatusUnauthorized || status == http.StatusForbidden {
			plain := newPlainThumbnailHTTPClient()
			imgBytes, status, err = downloadThumbnailBytes(ctx, plain, thumbURL, responseLimit)
			if err == nil && status >= 200 && status < 300 {
				return buildThumbnailResponse(imgBytes, "drive")
			}
		}
	}

	if status == http.StatusNotFound || status == http.StatusForbidden || status == http.StatusUnsupportedMediaType {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if err != nil {
		return ResponseError(fmt.Errorf("drive thumbnail fetch failed: %w", err))
	}
	return ResponseError(fmt.Errorf("drive thumbnail HTTP %d", status))
}

func downloadThumbnailBytes(ctx context.Context, client *http.Client, targetURL string, maxBytes int64) ([]byte, int, error) {
	if maxBytes <= 0 {
		maxBytes = maxThumbnailResponseBytes
	}
	initialParsed, err := url.Parse(strings.TrimSpace(targetURL))
	if err != nil || initialParsed.Host == "" {
		return nil, 0, fmt.Errorf("invalid thumbnail URL")
	}
	initialScheme := strings.ToLower(initialParsed.Scheme)
	if initialScheme != "http" && initialScheme != "https" {
		return nil, 0, fmt.Errorf("unsupported thumbnail URL scheme %q", initialParsed.Scheme)
	}

	curURL := initialParsed.String()
	curClient := client
	initialHost := initialParsed.Host

	for hop := 0; hop <= 5; hop++ {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, curURL, nil)
		if err != nil {
			return nil, 0, err
		}
		resp, err := curClient.Do(req)
		if err != nil {
			return nil, 0, err
		}

		// Handle redirects manually so cross-host CDN hops switch to a plain unauthenticated
		// HTTP client and never leak OAuth Bearer tokens or downgrade HTTPS to HTTP.
		if resp.StatusCode == http.StatusMovedPermanently ||
			resp.StatusCode == http.StatusFound ||
			resp.StatusCode == http.StatusSeeOther ||
			resp.StatusCode == http.StatusTemporaryRedirect ||
			resp.StatusCode == http.StatusPermanentRedirect {
			loc := strings.TrimSpace(resp.Header.Get("Location"))
			_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
			resp.Body.Close()
			if loc == "" {
				return nil, resp.StatusCode, nil
			}
			nextParsed, parseErr := req.URL.Parse(loc)
			if parseErr != nil {
				return nil, resp.StatusCode, parseErr
			}
			nextScheme := strings.ToLower(nextParsed.Scheme)
			if nextScheme != "http" && nextScheme != "https" {
				return nil, resp.StatusCode, fmt.Errorf("disallowed redirect scheme %q", nextParsed.Scheme)
			}
			if initialScheme == "https" && nextScheme != "https" {
				return nil, resp.StatusCode, errors.New("refused HTTPS to HTTP redirect downgrade")
			}
			if !strings.EqualFold(nextParsed.Host, initialHost) || !strings.EqualFold(nextScheme, initialScheme) {
				curClient = newPlainThumbnailHTTPClient()
			}
			curURL = nextParsed.String()
			continue
		}

		defer resp.Body.Close()
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
			return nil, resp.StatusCode, nil
		}
		data, err := readBoundedThumbnail(resp.Body, maxBytes)
		if err != nil {
			return nil, resp.StatusCode, err
		}
		return data, resp.StatusCode, nil
	}

	return nil, 0, errors.New("stopped after 5 redirects")
}

func fetchOneDriveThumbnail(ctx context.Context, mem *MemoryStorage, remote, filePath, fileID string, maxSize int) Response {
	itemID := fileID
	if itemID == "" {
		itemID = resolveObjectID(ctx, remote, filePath)
	}
	if itemID == "" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	driveID, _ := mem.GetValue(remote, "drive_id")
	driveID = strings.TrimSpace(driveID)
	if idx := strings.Index(itemID, "#"); idx > 0 && idx < len(itemID)-1 {
		driveID = itemID[:idx]
		itemID = itemID[idx+1:]
	}
	if !isValidCloudResourceID(itemID) || (driveID != "" && !isValidCloudResourceID(driveID)) {
		return ResponseError(fmt.Errorf("invalid OneDrive drive or item ID"))
	}

	graphRoot := resolveOneDriveGraphRoot(mem, remote)

	var itemBase string
	if driveID != "" {
		itemBase = fmt.Sprintf("%s/drives/%s/items/%s", graphRoot, url.PathEscape(driveID), url.PathEscape(itemID))
	} else {
		itemBase = fmt.Sprintf("%s/me/drive/items/%s", graphRoot, url.PathEscape(itemID))
	}

	client, err := buildOAuthThumbnailClient(ctx, remote, mem, "onedrive")
	if err != nil {
		return ResponseError(fmt.Errorf("onedrive thumbnail auth error: %w", err))
	}

	// Microsoft Graph guarantees "medium" (176px) everywhere; try custom c{size}x{size}
	// (plus "large" ~800px for screen-sized QuickPeek requests) and fall back cleanly.
	sizeCandidates := []string{"medium"}
	if maxSize > 512 {
		sizeCandidates = []string{fmt.Sprintf("c%dx%d", maxSize, maxSize), "large", "medium"}
	} else if maxSize > 176 {
		sizeCandidates = []string{fmt.Sprintf("c%dx%d", maxSize, maxSize), "medium"}
	}

	responseLimit := thumbnailResponseLimitForSize(maxSize)
	for i, sizeTag := range sizeCandidates {
		thumbURL := fmt.Sprintf("%s/thumbnails/0/%s/content", itemBase, sizeTag)
		data, status, err := downloadThumbnailBytes(ctx, client, thumbURL, responseLimit)
		if err != nil {
			return ResponseError(fmt.Errorf("onedrive thumbnail fetch failed: %w", err))
		}
		if status >= 200 && status < 300 {
			return buildThumbnailResponse(data, "onedrive")
		}
		if (status == http.StatusBadRequest || status == http.StatusNotFound) && i < len(sizeCandidates)-1 {
			continue
		}
		if status == http.StatusNotFound || status == http.StatusBadRequest || status == http.StatusUnsupportedMediaType {
			return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
		}
		return ResponseError(fmt.Errorf("onedrive thumbnail HTTP %d", status))
	}

	return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
}

func isDropboxThumbnailExtension(filePath string) bool {
	switch strings.ToLower(path.Ext(filePath)) {
	case ".jpg", ".jpeg", ".png", ".tiff", ".tif", ".gif", ".webp", ".ppm", ".bmp", ".heic", ".heif":
		return true
	default:
		return false
	}
}

// escapeDropboxHeaderJSON encodes all non-ASCII code points as \uXXXX (including UTF-16
// surrogate pairs for astral runes like emoji) as required by Dropbox's HTTP header spec.
func escapeDropboxHeaderJSON(raw string) string {
	var b strings.Builder
	b.Grow(len(raw))
	for _, r := range raw {
		if r <= 0x7F {
			b.WriteRune(r)
			continue
		}
		if r <= 0xFFFF {
			fmt.Fprintf(&b, "\\u%04x", r)
		} else {
			r1, r2 := utf16.EncodeRune(r)
			fmt.Fprintf(&b, "\\u%04x\\u%04x", r1, r2)
		}
	}
	return b.String()
}

func dropboxSizeTag(maxSize int) string {
	switch {
	case maxSize <= 128:
		return "w128h128"
	case maxSize <= 256:
		return "w256h256"
	case maxSize <= 480:
		return "w480h320"
	case maxSize <= 1024:
		return "w1024h768"
	default:
		return "w2048h1536"
	}
}

func fetchDropboxThumbnail(ctx context.Context, mem *MemoryStorage, remote, filePath, fileID string, maxSize int) Response {
	// Dropbox get_thumbnail_v2 only supports raster images; skip PDFs/videos/docs with 0 network bytes.
	if !isDropboxThumbnailExtension(filePath) {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	client, err := buildOAuthThumbnailClient(ctx, remote, mem, "dropbox")
	if err != nil {
		return ResponseError(fmt.Errorf("dropbox thumbnail auth error: %w", err))
	}

	resourcePath := "/" + strings.TrimLeft(sanitizeRelativePath(filePath), "/")
	if strings.HasPrefix(fileID, "id:") {
		resourcePath = fileID
	}

	argPayload := map[string]interface{}{
		"resource": map[string]string{
			".tag": "path",
			"path": resourcePath,
		},
		"format": "jpeg",
		"size":   dropboxSizeTag(maxSize),
		"mode":   "bestfit",
	}
	rawArg, err := json.Marshal(argPayload)
	if err != nil {
		return ResponseError(err)
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodPost, dropboxContentURL, nil)
	if err != nil {
		return ResponseError(err)
	}
	req.Header.Set("Dropbox-API-Arg", escapeDropboxHeaderJSON(string(rawArg)))

	resp, err := client.Do(req)
	if err != nil {
		return ResponseError(fmt.Errorf("dropbox thumbnail fetch failed: %w", err))
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusConflict || resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusUnsupportedMediaType {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return ResponseError(fmt.Errorf("dropbox thumbnail HTTP %d", resp.StatusCode))
	}

	data, err := readBoundedThumbnail(resp.Body, thumbnailResponseLimitForSize(maxSize))
	if err != nil {
		return ResponseError(err)
	}
	return buildThumbnailResponse(data, "dropbox")
}

func isNextcloudOrOwnCloud(mem *MemoryStorage, remote string) bool {
	vendor, _ := mem.GetValue(remote, "vendor")
	vendorLower := strings.ToLower(strings.TrimSpace(vendor))
	if vendorLower == "nextcloud" || vendorLower == "owncloud" {
		return true
	}
	rawURL, _ := mem.GetValue(remote, "url")
	lowerURL := strings.ToLower(rawURL)
	return strings.Contains(lowerURL, "/remote.php/dav/files/") ||
		strings.Contains(lowerURL, "/remote.php/webdav")
}

func buildNextcloudPreviewURL(rawRemoteURL, filePath string, maxSize int) (string, bool) {
	u, basePath, subRoot, ok := parseNextcloudWebdavURL(rawRemoteURL)
	if !ok {
		return "", false
	}

	cleanRel := strings.TrimLeft(sanitizeRelativePath(filePath), "/")
	fullRel := cleanRel
	if subRoot != "" {
		fullRel = subRoot + "/" + cleanRel
	}
	if !strings.HasPrefix(fullRel, "/") {
		fullRel = "/" + fullRel
	}

	previewURL := *u
	// Never retain embedded URL userinfo in constructed preview URLs so error
	// messages cannot accidentally leak Basic Auth credentials.
	previewURL.User = nil
	previewURL.Path = strings.TrimRight(basePath, "/") + "/index.php/core/preview"
	q := url.Values{}
	q.Set("file", fullRel)
	q.Set("x", strconv.Itoa(maxSize))
	q.Set("y", strconv.Itoa(maxSize))
	q.Set("a", "true")
	previewURL.RawQuery = q.Encode()
	return previewURL.String(), true
}

func fetchNextcloudThumbnail(ctx context.Context, mem *MemoryStorage, remote, filePath string, maxSize int) Response {
	rawURL, _ := mem.GetValue(remote, "url")
	previewURL, ok := buildNextcloudPreviewURL(rawURL, filePath, maxSize)
	if !ok {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, previewURL, nil)
	if err != nil {
		return ResponseError(err)
	}
	applyNextcloudAuthHeaders(req, mem, remote)

	client := newPlainThumbnailHTTPClient()
	resp, err := client.Do(req)
	if err != nil {
		return ResponseError(fmt.Errorf("nextcloud thumbnail fetch failed: %w", err))
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound ||
		resp.StatusCode == http.StatusForbidden ||
		resp.StatusCode == http.StatusUnsupportedMediaType ||
		resp.StatusCode == http.StatusNotImplemented {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		return ResponseError(fmt.Errorf("nextcloud thumbnail HTTP %d", resp.StatusCode))
	}

	data, err := readBoundedThumbnail(resp.Body, thumbnailResponseLimitForSize(maxSize))
	if err != nil {
		return ResponseError(err)
	}
	return buildThumbnailResponse(data, "nextcloud")
}

func isRangeFallbackImageExtension(filePath string) bool {
	switch strings.ToLower(path.Ext(filePath)) {
	case ".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp":
		return true
	default:
		return false
	}
}

func isJpegExtension(filePath string) bool {
	ext := strings.ToLower(path.Ext(filePath))
	return ext == ".jpg" || ext == ".jpeg"
}

func fetchRangeExifOrSmallImageThumbnail(ctx context.Context, remote, filePath string) Response {
	if !isRangeFallbackImageExtension(filePath) {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	fRoot, relPath, _, err := resolveRemoteFsAndRelPath(ctx, remote, filePath)
	if err != nil || relPath == "" {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	obj, err := fRoot.NewObject(ctx, relPath)
	if err != nil {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	objSize := obj.Size()
	if objSize <= 0 {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	// Case 1: Already thumbnail-sized image (<= 128 KB).
	if objSize <= maxSmallImageBytes {
		rc, err := obj.Open(ctx)
		if err != nil {
			return ResponseError(fmt.Errorf("failed to open small image: %w", err))
		}
		defer rc.Close()

		data, err := readBoundedThumbnail(rc, maxSmallImageBytes)
		if err != nil {
			return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
		}
		return buildThumbnailResponse(data, "small_image")
	}

	// Case 2: Larger JPEG -> strictly capped 64 KB range-read for embedded EXIF thumbnail.
	if !isJpegExtension(filePath) {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	rc, err := obj.Open(ctx, &fs.RangeOption{Start: 0, End: maxExifRangeBytes - 1})
	if err != nil {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	defer rc.Close()

	header, err := io.ReadAll(io.LimitReader(rc, maxExifRangeBytes))
	if err != nil || len(header) < 24 {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}

	thumbBytes, ok := extractExifJpegThumbnail(header)
	if !ok {
		return ResponseSuccess(ThumbnailResult{Source: "unsupported"})
	}
	return buildThumbnailResponse(thumbBytes, "exif")
}

// extractExifJpegThumbnail extracts an embedded JPEG thumbnail from the APP1 Exif IFD1
// metadata within a JPEG header buffer (at most 64 KB). Supports both II (little-endian)
// and MM (big-endian) TIFF byte orders.
func extractExifJpegThumbnail(buf []byte) ([]byte, bool) {
	if len(buf) < 4 || buf[0] != 0xFF || buf[1] != 0xD8 {
		return nil, false
	}

	pos := 2
	for pos+4 <= len(buf) {
		if buf[pos] != 0xFF {
			break
		}
		// Skip any fill 0xFF bytes.
		for pos < len(buf) && buf[pos] == 0xFF {
			pos++
		}
		if pos >= len(buf) {
			break
		}
		marker := buf[pos]
		pos++

		// SOS (Start of Scan) or EOI: metadata ended.
		if marker == 0xDA || marker == 0xD9 {
			break
		}
		// Standalone markers without length payload.
		if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
			continue
		}
		if pos+2 > len(buf) {
			break
		}
		segLen := int(binary.BigEndian.Uint16(buf[pos : pos+2]))
		if segLen < 2 {
			break
		}
		payloadStart := pos + 2
		payloadEnd := pos + segLen
		if payloadEnd > len(buf) {
			// Truncated APP1 inside our 64 KB cap: still inspect what we received for APP1.
			if marker != 0xE1 {
				break
			}
			payloadEnd = len(buf)
		}

		if marker == 0xE1 && payloadEnd-payloadStart >= 14 {
			app1 := buf[payloadStart:payloadEnd]
			if bytes.Equal(app1[:6], []byte{'E', 'x', 'i', 'f', 0x00, 0x00}) {
				if thumb, ok := parseTiffIFD1Thumbnail(app1[6:]); ok {
					return thumb, true
				}
			}
		}

		pos = payloadEnd
	}

	return nil, false
}

func parseTiffIFD1Thumbnail(tiff []byte) ([]byte, bool) {
	if len(tiff) < 8 {
		return nil, false
	}
	var order binary.ByteOrder
	switch {
	case tiff[0] == 'I' && tiff[1] == 'I':
		order = binary.LittleEndian
	case tiff[0] == 'M' && tiff[1] == 'M':
		order = binary.BigEndian
	default:
		return nil, false
	}

	if order.Uint16(tiff[2:4]) != 42 {
		return nil, false
	}

	tiffLen := uint64(len(tiff))
	ifd0Offset := uint64(order.Uint32(tiff[4:8]))
	if ifd0Offset < 8 || ifd0Offset > tiffLen || tiffLen-ifd0Offset < 2 {
		return nil, false
	}

	ifd0Count := uint64(order.Uint16(tiff[ifd0Offset : ifd0Offset+2]))
	nextIFDOffsetPos := ifd0Offset + 2 + ifd0Count*12
	if nextIFDOffsetPos > tiffLen || tiffLen-nextIFDOffsetPos < 4 {
		return nil, false
	}

	ifd1Offset := uint64(order.Uint32(tiff[nextIFDOffsetPos : nextIFDOffsetPos+4]))
	if ifd1Offset < 8 || ifd1Offset > tiffLen || tiffLen-ifd1Offset < 2 {
		return nil, false
	}

	ifd1Count := uint64(order.Uint16(tiff[ifd1Offset : ifd1Offset+2]))
	entriesStart := ifd1Offset + 2
	if ifd1Count == 0 || entriesStart > tiffLen || ifd1Count*12 > tiffLen-entriesStart {
		return nil, false
	}

	var thumbOffset uint32
	var thumbLength uint32
	var hasOffset, hasLength bool

	for i := uint64(0); i < ifd1Count; i++ {
		pos := entriesStart + i*12
		entry := tiff[pos : pos+12]
		tag := order.Uint16(entry[0:2])
		typ := order.Uint16(entry[2:4])
		count := order.Uint32(entry[4:8])
		if count != 1 {
			continue
		}
		var val uint32
		switch typ {
		case 3: // SHORT (uint16)
			val = uint32(order.Uint16(entry[8:10]))
		case 4: // LONG (uint32)
			val = order.Uint32(entry[8:12])
		default:
			continue
		}
		switch tag {
		case 0x0201: // JPEGInterchangeFormat
			thumbOffset = val
			hasOffset = true
		case 0x0202: // JPEGInterchangeFormatLength
			thumbLength = val
			hasLength = true
		}
	}

	if !hasOffset || !hasLength || thumbLength < 32 || thumbLength > maxExifRangeBytes {
		return nil, false
	}
	startU64 := uint64(thumbOffset)
	endU64 := startU64 + uint64(thumbLength)
	if startU64 >= tiffLen || endU64 <= startU64 || endU64 > tiffLen {
		return nil, false
	}

	thumb := tiff[int(startU64):int(endU64)]
	if len(thumb) < 3 || thumb[0] != 0xFF || thumb[1] != 0xD8 || thumb[2] != 0xFF {
		return nil, false
	}
	out := make([]byte, len(thumb))
	copy(out, thumb)
	return out, true
}
