package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/koofr/go-httpclient"
	"github.com/koofr/go-koofrclient"
	"github.com/rclone/rclone/fs/config/obscure"
	"github.com/t3rm1n4l/go-mega"
)

// Package-level API base URLs overridable in unit tests.
var (
	pcloudAPIBaseOverride  string
	boxAPIBaseURL          = "https://api.box.com/2.0"
	yandexAPIBaseURL       = "https://cloud-api.yandex.com/v1/disk"
	kdriveAPIBaseURL       = "https://api.infomaniak.com"
	seafileAPIBaseOverride string
	koofrAPIBaseOverride   string
)

const providerClientCacheTTL = 15 * time.Minute

type providerCacheKey struct {
	mem    *MemoryStorage
	remote string
}

type cachedMegaClient struct {
	client    *mega.Mega
	expiresAt time.Time
}

type cachedKoofrClient struct {
	client    *koofrclient.KoofrClient
	baseURL   string
	expiresAt time.Time
}

type cachedSeafileToken struct {
	baseURL   string
	token     string
	expiresAt time.Time
}

type cachedStringValue struct {
	value     string
	expiresAt time.Time
}

var (
	providerCacheMu sync.RWMutex
	megaClients     = make(map[providerCacheKey]cachedMegaClient)
	koofrClients    = make(map[providerCacheKey]cachedKoofrClient)
	seafileTokens   = make(map[providerCacheKey]cachedSeafileToken)
	boxUserIDs      = make(map[providerCacheKey]cachedStringValue)
)

func invalidateProviderClientCache(remote string) {
	trimmed := strings.TrimSpace(remote)
	providerCacheMu.Lock()
	defer providerCacheMu.Unlock()
	for k := range megaClients {
		if k.remote == trimmed {
			delete(megaClients, k)
		}
	}
	for k := range koofrClients {
		if k.remote == trimmed {
			delete(koofrClients, k)
		}
	}
	for k := range seafileTokens {
		if k.remote == trimmed {
			delete(seafileTokens, k)
		}
	}
	for k := range boxUserIDs {
		if k.remote == trimmed {
			delete(boxUserIDs, k)
		}
	}
}

func clearProviderClientCaches() {
	providerCacheMu.Lock()
	defer providerCacheMu.Unlock()
	megaClients = make(map[providerCacheKey]cachedMegaClient)
	koofrClients = make(map[providerCacheKey]cachedKoofrClient)
	seafileTokens = make(map[providerCacheKey]cachedSeafileToken)
	boxUserIDs = make(map[providerCacheKey]cachedStringValue)
}

func isValidCloudResourceID(id string) bool {
	trimmed := strings.TrimSpace(id)
	if trimmed == "" || trimmed == "." || trimmed == ".." {
		return false
	}
	if strings.ContainsAny(trimmed, "/\\\r\n\x00") {
		return false
	}
	lower := strings.ToLower(trimmed)
	if strings.Contains(lower, "%2e") || strings.Contains(lower, "%2f") || strings.Contains(lower, "%5c") {
		return false
	}
	return true
}

func isValidHeaderToken(val string) bool {
	if val == "" {
		return false
	}
	return !strings.ContainsAny(val, "\r\n\x00 ,;")
}

func isLoopbackHost(host string) bool {
	h := strings.ToLower(strings.TrimSpace(host))
	if h == "localhost" || h == "127.0.0.1" || h == "::1" {
		return true
	}
	if ip := net.ParseIP(h); ip != nil && ip.IsLoopback() {
		return true
	}
	return false
}

func normalizeSecureAPIBaseURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", fmt.Errorf("empty API base URL")
	}
	u, err := url.Parse(trimmed)
	if err != nil || u.Scheme == "" || u.Host == "" {
		return "", fmt.Errorf("invalid API base URL")
	}
	scheme := strings.ToLower(u.Scheme)
	if scheme != "https" && !(scheme == "http" && isLoopbackHost(u.Hostname())) {
		return "", fmt.Errorf("insecure API base URL scheme %q (HTTPS required)", u.Scheme)
	}
	u.User = nil
	return strings.TrimRight(u.String(), "/"), nil
}

func resolvePCloudAPIBase(mem *MemoryStorage, remote string) string {
	if strings.TrimSpace(pcloudAPIBaseOverride) != "" {
		if norm, err := normalizeSecureAPIBaseURL(pcloudAPIBaseOverride); err == nil {
			return norm
		}
		return strings.TrimRight(strings.TrimSpace(pcloudAPIBaseOverride), "/")
	}
	host := ""
	if mem != nil {
		host, _ = mem.GetValue(remote, "hostname")
	}
	host = strings.ToLower(strings.TrimSpace(host))
	if !isValidPCloudHostname(host) {
		host = "api.pcloud.com"
	}
	return "https://" + host
}

func resolveKDriveAPIBase(mem *MemoryStorage, remote string) string {
	if mem != nil {
		if ep, ok := mem.GetValue(remote, "endpoint"); ok && strings.TrimSpace(ep) != "" {
			if norm, err := normalizeSecureAPIBaseURL(ep); err == nil {
				return norm
			}
			return ""
		}
	}
	if norm, err := normalizeSecureAPIBaseURL(kdriveAPIBaseURL); err == nil {
		return norm
	}
	return strings.TrimRight(kdriveAPIBaseURL, "/")
}

func resolveKoofrAPIBase(mem *MemoryStorage, remote string) string {
	if strings.TrimSpace(koofrAPIBaseOverride) != "" {
		if norm, err := normalizeSecureAPIBaseURL(koofrAPIBaseOverride); err == nil {
			return norm
		}
		return ""
	}
	endpoint := ""
	provider := ""
	if mem != nil {
		endpoint, _ = mem.GetValue(remote, "endpoint")
		provider, _ = mem.GetValue(remote, "provider")
	}
	endpoint = strings.TrimSpace(endpoint)
	provider = strings.ToLower(strings.TrimSpace(provider))
	if provider == "" {
		if endpoint == "" || strings.HasPrefix(endpoint, "https://app.koofr.net") {
			provider = "koofr"
		} else if strings.HasPrefix(endpoint, "https://storage.rcs-rds.ro") {
			provider = "digistorage"
		}
	}
	switch provider {
	case "koofr":
		return "https://app.koofr.net"
	case "digistorage":
		return "https://storage.rcs-rds.ro"
	default:
		if norm, err := normalizeSecureAPIBaseURL(endpoint); err == nil {
			return norm
		}
		return ""
	}
}

func resolveSeafileAPIBase(mem *MemoryStorage, remote string) (string, error) {
	if strings.TrimSpace(seafileAPIBaseOverride) != "" {
		return normalizeSecureAPIBaseURL(seafileAPIBaseOverride)
	}
	rawURL := ""
	if mem != nil {
		rawURL, _ = mem.GetValue(remote, "url")
	}
	rawURL = strings.TrimSpace(rawURL)
	if rawURL == "" {
		return "", fmt.Errorf("seafile remote %q is missing url", remote)
	}
	norm, err := normalizeSecureAPIBaseURL(rawURL)
	if err != nil {
		return "", fmt.Errorf("seafile remote %q has invalid url: %w", remote, err)
	}
	return norm, nil
}

func revealConfigPassword(mem *MemoryStorage, remote, key string) string {
	if mem == nil {
		return ""
	}
	raw, ok := mem.GetValue(remote, key)
	if !ok || raw == "" {
		return ""
	}
	if revealed, err := obscure.Reveal(raw); err == nil {
		return revealed
	}
	return raw
}

func getMegaClient(_ context.Context, mem *MemoryStorage, remote string) (*mega.Mega, error) {
	key := providerCacheKey{mem: mem, remote: strings.TrimSpace(remote)}
	now := time.Now()

	providerCacheMu.RLock()
	if entry, ok := megaClients[key]; ok && entry.client != nil && now.Before(entry.expiresAt) {
		providerCacheMu.RUnlock()
		return entry.client, nil
	}
	providerCacheMu.RUnlock()

	if mem == nil {
		return nil, fmt.Errorf("mega remote %q not found", remote)
	}
	user, _ := mem.GetValue(remote, "user")
	user = strings.TrimSpace(user)
	pass := revealConfigPassword(mem, remote, "pass")
	twoFA, _ := mem.GetValue(remote, "2fa")
	twoFA = strings.TrimSpace(twoFA)

	if user == "" || pass == "" {
		return nil, fmt.Errorf("mega remote %q requires user and password", remote)
	}

	m := mega.New()
	m.SetTimeOut(30 * time.Second)
	var err error
	if twoFA != "" {
		err = m.MultiFactorLogin(user, pass, twoFA)
	} else {
		err = m.Login(user, pass)
	}
	if err != nil {
		return nil, fmt.Errorf("mega login failed: %w", err)
	}

	providerCacheMu.Lock()
	megaClients[key] = cachedMegaClient{client: m, expiresAt: now.Add(providerClientCacheTTL)}
	providerCacheMu.Unlock()
	return m, nil
}

func getKoofrClient(_ context.Context, mem *MemoryStorage, remote string) (*koofrclient.KoofrClient, string, error) {
	key := providerCacheKey{mem: mem, remote: strings.TrimSpace(remote)}
	now := time.Now()

	providerCacheMu.RLock()
	if entry, ok := koofrClients[key]; ok && entry.client != nil && now.Before(entry.expiresAt) {
		providerCacheMu.RUnlock()
		return entry.client, entry.baseURL, nil
	}
	providerCacheMu.RUnlock()

	if mem == nil {
		return nil, "", fmt.Errorf("koofr remote %q not found", remote)
	}
	baseURL := resolveKoofrAPIBase(mem, remote)
	if baseURL == "" {
		return nil, "", fmt.Errorf("koofr remote %q is missing endpoint", remote)
	}
	user, _ := mem.GetValue(remote, "user")
	user = strings.TrimSpace(user)
	pass := revealConfigPassword(mem, remote, "password")
	if user == "" || pass == "" {
		return nil, "", fmt.Errorf("koofr remote %q requires user and password", remote)
	}

	hc := httpclient.New()
	hc.Client = newPlainHTTPClient(30 * time.Second)
	client := koofrclient.NewKoofrClientWithHTTPClient(baseURL, hc)
	basicAuth := "Basic " + base64.StdEncoding.EncodeToString([]byte(user+":"+pass))
	client.HTTPClient.Headers.Set("Authorization", basicAuth)

	providerCacheMu.Lock()
	koofrClients[key] = cachedKoofrClient{
		client:    client,
		baseURL:   baseURL,
		expiresAt: now.Add(providerClientCacheTTL),
	}
	providerCacheMu.Unlock()
	return client, baseURL, nil
}

func getSeafileAuth(ctx context.Context, mem *MemoryStorage, remote string) (string, string, *http.Client, error) {
	if mem == nil {
		return "", "", nil, fmt.Errorf("seafile remote %q not found", remote)
	}
	baseURL, err := resolveSeafileAPIBase(mem, remote)
	if err != nil {
		return "", "", nil, err
	}
	client := newPlainHTTPClient(20 * time.Second)

	key := providerCacheKey{mem: mem, remote: strings.TrimSpace(remote)}
	now := time.Now()
	providerCacheMu.RLock()
	if entry, ok := seafileTokens[key]; ok && entry.token != "" && entry.baseURL == baseURL && now.Before(entry.expiresAt) {
		providerCacheMu.RUnlock()
		return baseURL, entry.token, client, nil
	}
	providerCacheMu.RUnlock()

	if tok, ok := mem.GetValue(remote, "auth_token"); ok && strings.TrimSpace(tok) != "" {
		token := strings.TrimSpace(tok)
		providerCacheMu.Lock()
		seafileTokens[key] = cachedSeafileToken{baseURL: baseURL, token: token, expiresAt: now.Add(providerClientCacheTTL)}
		providerCacheMu.Unlock()
		return baseURL, token, client, nil
	}

	user, _ := mem.GetValue(remote, "user")
	user = strings.TrimSpace(user)
	pass := revealConfigPassword(mem, remote, "pass")
	if user == "" || pass == "" {
		return "", "", nil, fmt.Errorf("seafile remote %q requires auth_token or user/pass", remote)
	}

	form := url.Values{}
	form.Set("username", user)
	form.Set("password", pass)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, baseURL+"/api2/auth-token/", strings.NewReader(form.Encode()))
	if err != nil {
		return "", "", nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	resp, err := client.Do(req)
	if err != nil {
		return "", "", nil, fmt.Errorf("seafile auth request failed: %w", err)
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", "", nil, fmt.Errorf("seafile auth failed HTTP %d", resp.StatusCode)
	}
	var parsed struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil || strings.TrimSpace(parsed.Token) == "" {
		return "", "", nil, fmt.Errorf("seafile auth returned no token")
	}
	token := strings.TrimSpace(parsed.Token)
	providerCacheMu.Lock()
	seafileTokens[key] = cachedSeafileToken{baseURL: baseURL, token: token, expiresAt: now.Add(providerClientCacheTTL)}
	providerCacheMu.Unlock()
	return baseURL, token, client, nil
}

func getBoxCurrentUserID(ctx context.Context, mem *MemoryStorage, remote string, client *http.Client) (string, error) {
	key := providerCacheKey{mem: mem, remote: strings.TrimSpace(remote)}
	now := time.Now()
	providerCacheMu.RLock()
	if entry, ok := boxUserIDs[key]; ok && entry.value != "" && now.Before(entry.expiresAt) {
		providerCacheMu.RUnlock()
		return entry.value, nil
	}
	providerCacheMu.RUnlock()

	endpoint := strings.TrimRight(boxAPIBaseURL, "/") + "/users/me?fields=id"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return "", err
	}
	resp, err := client.Do(req)
	if err != nil {
		return "", fmt.Errorf("box users/me request failed: %w", err)
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
	if err != nil {
		return "", err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", fmt.Errorf("box users/me HTTP %d", resp.StatusCode)
	}
	var parsed struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(body, &parsed); err != nil || strings.TrimSpace(parsed.ID) == "" {
		return "", fmt.Errorf("box users/me returned empty user id")
	}
	uid := strings.TrimSpace(parsed.ID)
	providerCacheMu.Lock()
	boxUserIDs[key] = cachedStringValue{value: uid, expiresAt: now.Add(providerClientCacheTTL)}
	providerCacheMu.Unlock()
	return uid, nil
}
