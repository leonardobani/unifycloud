package main

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestMediaStream_LocalObject_RangeSeekAndTokenRevocation(t *testing.T) {
	tmpDir := t.TempDir()
	payload := bytes.Repeat([]byte("0123456789ABCDEF"), 4096) // 64 KB
	videoPath := filepath.Join(tmpDir, "clip.mp4")
	if err := os.WriteFile(videoPath, payload, 0600); err != nil {
		t.Fatal(err)
	}

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_stream_local", map[string]string{
		"type": "local",
		"root": tmpDir,
	})
	defer mem.DeleteSection("test_stream_local")

	reqJSON, _ := json.Marshal(MediaStreamRequest{
		Remote:   "test_stream_local",
		FilePath: "clip.mp4",
		FileName: "clip.mp4",
	})
	resp := StartMediaStreamInternal(string(reqJSON))
	if !resp.Success {
		t.Fatalf("StartMediaStreamInternal failed: %s", resp.Error)
	}
	res := resp.Data.(MediaStreamResult)
	if !strings.HasPrefix(res.URL, "http://127.0.0.1:") {
		t.Fatalf("expected loopback 127.0.0.1 URL, got %s", res.URL)
	}
	if res.MimeType != "video/mp4" || res.Size != int64(len(payload)) || !res.SupportsRange {
		t.Fatalf("unexpected stream metadata: %+v", res)
	}

	// 1. HEAD request returns Content-Length & Accept-Ranges.
	headResp, err := http.Head(res.URL)
	if err != nil {
		t.Fatalf("HEAD failed: %v", err)
	}
	headResp.Body.Close()
	if headResp.StatusCode != http.StatusOK || headResp.Header.Get("Accept-Ranges") != "bytes" {
		t.Fatalf("unexpected HEAD response: status=%d accept-ranges=%q", headResp.StatusCode, headResp.Header.Get("Accept-Ranges"))
	}

	// 2. Range request returns exact 206 Partial Content slice.
	req, _ := http.NewRequest(http.MethodGet, res.URL, nil)
	req.Header.Set("Range", "bytes=1024-2047")
	rangeResp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("Range GET failed: %v", err)
	}
	gotSlice, _ := io.ReadAll(rangeResp.Body)
	rangeResp.Body.Close()
	if rangeResp.StatusCode != http.StatusPartialContent {
		t.Fatalf("expected 206 Partial Content, got %d", rangeResp.StatusCode)
	}
	if !bytes.Equal(gotSlice, payload[1024:2048]) {
		t.Fatalf("range slice mismatch: got %d bytes", len(gotSlice))
	}

	// 3. Invalid token returns 404.
	badURL := strings.Replace(res.URL, "/stream/", "/stream/0000", 1)
	badResp, err := http.Get(badURL)
	if err != nil {
		t.Fatalf("bad token GET failed: %v", err)
	}
	badResp.Body.Close()
	if badResp.StatusCode != http.StatusNotFound {
		t.Fatalf("expected 404 for bad token, got %d", badResp.StatusCode)
	}

	// 4. Stopping stream revokes token immediately.
	stopResp := StopMediaStreamInternal(res.StreamID)
	if !stopResp.Success {
		t.Fatalf("StopMediaStreamInternal failed: %s", stopResp.Error)
	}
	afterStop, err := http.Get(res.URL)
	if err != nil {
		t.Fatalf("post-stop GET failed: %v", err)
	}
	afterStop.Body.Close()
	if afterStop.StatusCode != http.StatusNotFound {
		t.Fatalf("expected 404 after StopMediaStream, got %d", afterStop.StatusCode)
	}
}

func TestMediaStream_SharedDrive_ForwardsRangeAndResourceKey(t *testing.T) {
	payload := []byte("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")
	var gotRange string
	var gotRK string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotRange = r.Header.Get("Range")
		gotRK = r.Header.Get("X-Goog-Drive-Resource-Keys")
		w.Header().Set("Accept-Ranges", "bytes")
		w.Header().Set("Content-Range", "bytes 10-19/36")
		w.WriteHeader(http.StatusPartialContent)
		_, _ = w.Write(payload[10:20])
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_shared_stream_drv", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_shared_stream_drv")

	reqJSON, _ := json.Marshal(MediaStreamRequest{
		Remote:      sharedRemotePrefix + "test_shared_stream_drv",
		RemoteType:  "drive",
		ItemID:      "vid_123",
		FileName:    "demo.mp4",
		Size:        int64(len(payload)),
		IsShared:    true,
		ResourceKey: "rk_abc",
	})
	resp := StartMediaStreamInternal(string(reqJSON))
	if !resp.Success {
		t.Fatalf("StartMediaStreamInternal shared drive failed: %s", resp.Error)
	}
	res := resp.Data.(MediaStreamResult)
	defer StopMediaStreamInternal(res.StreamID)

	req, _ := http.NewRequest(http.MethodGet, res.URL, nil)
	req.Header.Set("Range", "bytes=10-19")
	rResp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("shared range GET failed: %v", err)
	}
	body, _ := io.ReadAll(rResp.Body)
	rResp.Body.Close()

	if rResp.StatusCode != http.StatusPartialContent {
		t.Fatalf("expected 206, got %d", rResp.StatusCode)
	}
	if gotRange != "bytes=10-19" {
		t.Fatalf("expected Range header forwarded, got %q", gotRange)
	}
	if gotRK != "vid_123/rk_abc" {
		t.Fatalf("expected X-Goog-Drive-Resource-Keys forwarded, got %q", gotRK)
	}
	if string(body) != string(payload[10:20]) {
		t.Fatalf("unexpected body %q", string(body))
	}
}
