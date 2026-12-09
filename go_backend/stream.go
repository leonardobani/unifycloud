package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"path"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/rclone/rclone/fs"
)

// MediaStreamRequest describes a media file to expose over the loopback HTTP Range proxy.
type MediaStreamRequest struct {
	Remote        string `json:"remote"`
	RemoteType    string `json:"remote_type,omitempty"`
	FilePath      string `json:"file_path"`
	FileName      string `json:"file_name,omitempty"`
	MimeType      string `json:"mime_type,omitempty"`
	Size          int64  `json:"size,omitempty"`
	IsShared      bool   `json:"is_shared,omitempty"`
	ItemID        string `json:"item_id,omitempty"`
	RemoteDriveID string `json:"remote_drive_id,omitempty"`
	IsMounted     bool   `json:"is_mounted,omitempty"`
	WebURL        string `json:"web_url,omitempty"`
	ResourceKey   string `json:"resource_key,omitempty"`
}

// MediaStreamResult is returned by StartMediaStreamInternal.
type MediaStreamResult struct {
	StreamID      string `json:"stream_id"`
	URL           string `json:"url"`
	Size          int64  `json:"size"`
	MimeType      string `json:"mime_type"`
	SupportsRange bool   `json:"supports_range"`
}

type mediaStreamSession struct {
	id            string
	token         string
	fileName      string
	mimeType      string
	size          int64
	modTime       time.Time
	supportsRange bool

	ctx    context.Context
	cancel context.CancelFunc

	// Standard rclone object (covers Drive, OneDrive, Dropbox, WebDAV, S3, SFTP, Crypt E2E Vaults).
	obj fs.Object

	// Shared-with-me direct HTTP passthrough (Drive / OneDrive).
	sharedReq *MediaStreamRequest
}

type mediaStreamManager struct {
	mu       sync.RWMutex
	listener net.Listener
	server   *http.Server
	baseURL  string
	sessions map[string]*mediaStreamSession // keyed by streamID
	byToken  map[string]*mediaStreamSession // keyed by 64-hex token
	counter  atomic.Uint64
}

var globalMediaStreams = &mediaStreamManager{
	sessions: make(map[string]*mediaStreamSession),
	byToken:  make(map[string]*mediaStreamSession),
}

func (m *mediaStreamManager) ensureStarted() (string, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.server != nil && m.baseURL != "" {
		return m.baseURL, nil
	}

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return "", fmt.Errorf("failed to bind loopback media stream listener: %w", err)
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/stream/", m.handleStreamRequest)

	srv := &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
	}

	m.listener = ln
	m.server = srv
	m.baseURL = fmt.Sprintf("http://%s", ln.Addr().String())

	go func() {
		_ = srv.Serve(ln)
	}()

	return m.baseURL, nil
}

func (m *mediaStreamManager) registerSession(sess *mediaStreamSession) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.sessions[sess.id] = sess
	m.byToken[sess.token] = sess
}

func (m *mediaStreamManager) stopSession(streamID string) bool {
	m.mu.Lock()
	sess, ok := m.sessions[streamID]
	if ok {
		delete(m.sessions, streamID)
		delete(m.byToken, sess.token)
	}
	m.mu.Unlock()

	if ok && sess != nil && sess.cancel != nil {
		sess.cancel()
	}
	return ok
}

func (m *mediaStreamManager) lookupByToken(token string) *mediaStreamSession {
	m.mu.RLock()
	defer m.mu.RUnlock()
	for storedToken, sess := range m.byToken {
		if subtle.ConstantTimeCompare([]byte(storedToken), []byte(token)) == 1 {
			return sess
		}
	}
	return nil
}

func generateStreamToken() (string, error) {
	var buf [32]byte
	if _, err := rand.Read(buf[:]); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf[:]), nil
}

func inferMediaMimeType(fileName, provided string) string {
	trimmed := strings.TrimSpace(provided)
	if trimmed != "" && trimmed != "application/octet-stream" {
		return trimmed
	}
	switch strings.ToLower(path.Ext(fileName)) {
	case ".mp4":
		return "video/mp4"
	case ".m4v":
		return "video/x-m4v"
	case ".mov":
		return "video/quicktime"
	case ".webm":
		return "video/webm"
	case ".mkv":
		return "video/x-matroska"
	case ".3gp":
		return "video/3gpp"
	case ".avi":
		return "video/x-msvideo"
	case ".pdf":
		return "application/pdf"
	default:
		return "application/octet-stream"
	}
}

// StartMediaStreamInternal opens a loopback HTTP Range stream for a cloud, shared,
// or Crypt E2E vault media item.
func StartMediaStreamInternal(requestJSON string) Response {
	var req MediaStreamRequest
	if err := json.Unmarshal([]byte(strings.TrimSpace(requestJSON)), &req); err != nil {
		return ResponseError(fmt.Errorf("invalid media stream request: %w", err))
	}

	rawRemote := strings.TrimSpace(req.Remote)
	isShared := req.IsShared || isSharedRemoteKey(rawRemote)
	baseRemote := stripSharedRemotePrefix(rawRemote)
	filePath := strings.TrimSpace(req.FilePath)
	if baseRemote == "" {
		return ResponseError(errors.New("remote is required"))
	}
	if filePath != "" && containsDotDotSegment(filePath) {
		return ResponseError(errors.New("invalid file path"))
	}

	baseURL, err := globalMediaStreams.ensureStarted()
	if err != nil {
		return ResponseError(err)
	}

	token, err := generateStreamToken()
	if err != nil {
		return ResponseError(fmt.Errorf("failed to generate stream token: %w", err))
	}

	streamID := fmt.Sprintf("stream_%d", globalMediaStreams.counter.Add(1))
	fileName := strings.TrimSpace(req.FileName)
	if fileName == "" {
		fileName = path.Base(filePath)
	}
	if fileName == "" || fileName == "." || fileName == "/" {
		fileName = "media.bin"
	}
	mimeType := inferMediaMimeType(fileName, req.MimeType)

	sessCtx, sessCancel := context.WithCancel(context.Background())

	var sess *mediaStreamSession

	// Shared Drive/OneDrive items stream via upstream HTTP Range passthrough.
	// Mounted Dropbox / Nextcloud WebDAV shared items & all normal/Crypt remotes
	// stream directly through rclone fs.Object with exact RangeOption support.
	mem := getMemStorage()
	remoteType := strings.ToLower(strings.TrimSpace(req.RemoteType))
	if remoteType == "" && mem != nil {
		if t, ok := mem.GetValue(baseRemote, "type"); ok {
			remoteType = strings.ToLower(strings.TrimSpace(t))
		}
	}

	if isShared && (remoteType == "drive" || remoteType == "onedrive") {
		reqCopy := req
		reqCopy.Remote = baseRemote
		reqCopy.RemoteType = remoteType
		sess = &mediaStreamSession{
			id:            streamID,
			token:         token,
			fileName:      fileName,
			mimeType:      mimeType,
			size:          req.Size,
			modTime:       time.Now().UTC(),
			supportsRange: true,
			ctx:           sessCtx,
			cancel:        sessCancel,
			sharedReq:     &reqCopy,
		}
	} else {
		if filePath == "" {
			sessCancel()
			return ResponseError(errors.New("file_path is required"))
		}
		fRoot, relPath, _, err := resolveRemoteFsAndRelPath(sessCtx, baseRemote, filePath)
		if err != nil {
			sessCancel()
			return ResponseError(fmt.Errorf("failed to resolve remote fs: %w", err))
		}
		obj, err := fRoot.NewObject(sessCtx, relPath)
		if err != nil {
			sessCancel()
			return ResponseError(fmt.Errorf("failed to locate media object: %w", err))
		}
		size := obj.Size()
		if size < 0 {
			size = req.Size
		}
		sess = &mediaStreamSession{
			id:            streamID,
			token:         token,
			fileName:      fileName,
			mimeType:      mimeType,
			size:          size,
			modTime:       obj.ModTime(sessCtx),
			supportsRange: size >= 0,
			ctx:           sessCtx,
			cancel:        sessCancel,
			obj:           obj,
		}
	}

	globalMediaStreams.registerSession(sess)

	streamURL := fmt.Sprintf("%s/stream/%s/%s", baseURL, token, url.PathEscape(fileName))
	return ResponseSuccess(MediaStreamResult{
		StreamID:      streamID,
		URL:           streamURL,
		Size:          sess.size,
		MimeType:      sess.mimeType,
		SupportsRange: sess.supportsRange,
	})
}

// StopMediaStreamInternal revokes a stream token and cancels any active upstream reads.
func StopMediaStreamInternal(streamID string) Response {
	stopped := globalMediaStreams.stopSession(strings.TrimSpace(streamID))
	return ResponseSuccess(map[string]bool{"stopped": stopped})
}

func (m *mediaStreamManager) handleStreamRequest(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}

	// Expected path: /stream/<64-hex-token>/<filename>
	trimmed := strings.TrimPrefix(r.URL.Path, "/stream/")
	parts := strings.SplitN(trimmed, "/", 2)
	if len(parts) == 0 || len(parts[0]) != 64 {
		http.NotFound(w, r)
		return
	}

	sess := m.lookupByToken(parts[0])
	if sess == nil || sess.ctx.Err() != nil {
		http.NotFound(w, r)
		return
	}

	reqCtx, cancel := context.WithCancel(r.Context())
	defer cancel()
	go func() {
		select {
		case <-sess.ctx.Done():
			cancel()
		case <-reqCtx.Done():
		}
	}()

	if sess.obj != nil {
		w.Header().Set("Content-Type", sess.mimeType)
		w.Header().Set("Cache-Control", "no-store")
		seeker := &rcloneObjectReadSeeker{
			ctx:  reqCtx,
			obj:  sess.obj,
			size: sess.size,
		}
		defer seeker.Close()
		http.ServeContent(w, r, sess.fileName, sess.modTime, seeker)
		return
	}

	if sess.sharedReq != nil {
		m.serveSharedRangeStream(reqCtx, w, r, sess)
		return
	}

	http.NotFound(w, r)
}

type rcloneObjectReadSeeker struct {
	ctx      context.Context
	obj      fs.Object
	size     int64
	offset   int64
	rc       io.ReadCloser
	rcOffset int64
}

func (s *rcloneObjectReadSeeker) Close() error {
	if s.rc != nil {
		err := s.rc.Close()
		s.rc = nil
		return err
	}
	return nil
}

func (s *rcloneObjectReadSeeker) Seek(offset int64, whence int) (int64, error) {
	var next int64
	switch whence {
	case io.SeekStart:
		next = offset
	case io.SeekCurrent:
		next = s.offset + offset
	case io.SeekEnd:
		next = s.size + offset
	default:
		return 0, errors.New("invalid seek whence")
	}
	if next < 0 {
		return 0, errors.New("negative seek position")
	}
	s.offset = next
	return s.offset, nil
}

func (s *rcloneObjectReadSeeker) Read(p []byte) (int, error) {
	if s.size >= 0 && s.offset >= s.size {
		return 0, io.EOF
	}
	if s.rc == nil || s.rcOffset != s.offset {
		_ = s.Close()
		var opts []fs.OpenOption
		if s.offset > 0 {
			opts = append(opts, &fs.RangeOption{Start: s.offset, End: -1})
		}
		rc, err := s.obj.Open(s.ctx, opts...)
		if err != nil {
			return 0, err
		}
		s.rc = rc
		s.rcOffset = s.offset
	}

	n, err := s.rc.Read(p)
	s.offset += int64(n)
	s.rcOffset += int64(n)
	return n, err
}

func (m *mediaStreamManager) serveSharedRangeStream(
	ctx context.Context,
	w http.ResponseWriter,
	r *http.Request,
	sess *mediaStreamSession,
) {
	mem := getMemStorage()
	if mem == nil {
		http.Error(w, "storage unavailable", http.StatusServiceUnavailable)
		return
	}

	req := sess.sharedReq
	var targetURL string
	var extraHeaders map[string]string

	switch req.RemoteType {
	case "drive":
		if strings.TrimSpace(req.ItemID) == "" {
			http.NotFound(w, r)
			return
		}
		targetURL = fmt.Sprintf(
			"%s/drive/v3/files/%s?alt=media&supportsAllDrives=true",
			strings.TrimRight(driveAPIBaseURL, "/"),
			url.PathEscape(strings.TrimSpace(req.ItemID)),
		)
		if rk := strings.TrimSpace(req.ResourceKey); rk != "" {
			extraHeaders = map[string]string{
				"X-Goog-Drive-Resource-Keys": fmt.Sprintf("%s/%s", strings.TrimSpace(req.ItemID), rk),
			}
		}
	case "onedrive":
		itemID := strings.TrimSpace(req.ItemID)
		if itemID == "" {
			http.NotFound(w, r)
			return
		}
		driveID := strings.TrimSpace(req.RemoteDriveID)
		if driveID == "" {
			driveID, _ = mem.GetValue(req.Remote, "drive_id")
			driveID = strings.TrimSpace(driveID)
		}
		region, _ := mem.GetValue(req.Remote, "region")
		graphBase, ok := oneDriveGraphBase[strings.ToLower(strings.TrimSpace(region))]
		if !ok {
			graphBase = oneDriveGraphBase["global"]
		}
		graphRoot := strings.TrimRight(graphBase, "/") + "/v1.0"
		if driveID != "" {
			targetURL = fmt.Sprintf("%s/drives/%s/items/%s/content", graphRoot, url.PathEscape(driveID), url.PathEscape(itemID))
		} else {
			targetURL = fmt.Sprintf("%s/me/drive/items/%s/content", graphRoot, url.PathEscape(itemID))
		}
	default:
		http.Error(w, "unsupported shared stream provider", http.StatusNotImplemented)
		return
	}

	client, err := buildOAuthRemoteClient(ctx, req.Remote, mem, req.RemoteType, 0)
	if err != nil {
		http.Error(w, "auth error", http.StatusBadGateway)
		return
	}

	curURL := targetURL
	curClient := client
	initialParsed, err := url.Parse(curURL)
	if err != nil {
		http.Error(w, "invalid upstream URL", http.StatusBadGateway)
		return
	}

	var resp *http.Response
	for hop := 0; hop <= 5; hop++ {
		upReq, err := http.NewRequestWithContext(ctx, r.Method, curURL, nil)
		if err != nil {
			http.Error(w, "upstream request error", http.StatusBadGateway)
			return
		}
		if rng := r.Header.Get("Range"); rng != "" {
			upReq.Header.Set("Range", rng)
		}
		for k, v := range extraHeaders {
			upReq.Header.Set(k, v)
		}
		resp, err = curClient.Do(upReq)
		if err != nil {
			http.Error(w, "upstream fetch failed", http.StatusBadGateway)
			return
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
				http.Error(w, "empty redirect", http.StatusBadGateway)
				return
			}
			nextParsed, parseErr := upReq.URL.Parse(loc)
			if parseErr != nil {
				http.Error(w, "invalid redirect", http.StatusBadGateway)
				return
			}
			if !strings.EqualFold(nextParsed.Host, initialParsed.Host) {
				curClient = newPlainHTTPClient(0)
				extraHeaders = nil
			}
			curURL = nextParsed.String()
			continue
		}
		break
	}
	if resp == nil {
		http.Error(w, "too many redirects", http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()

	w.Header().Set("Content-Type", sess.mimeType)
	w.Header().Set("Cache-Control", "no-store")
	for _, h := range []string{"Content-Length", "Content-Range", "Accept-Ranges"} {
		if val := resp.Header.Get(h); val != "" {
			w.Header().Set(h, val)
		}
	}
	w.WriteHeader(resp.StatusCode)
	if r.Method != http.MethodHead {
		_, _ = io.Copy(w, resp.Body)
	}
}
