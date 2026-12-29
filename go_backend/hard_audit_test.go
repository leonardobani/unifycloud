package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/config"
	"github.com/rclone/rclone/fs/hash"
	"github.com/rclone/rclone/fs/object"
)

type stubUnknownSizeObject struct {
	fsObj fs.Fs
	name  string
	data  []byte
}

func (o *stubUnknownSizeObject) Fs() fs.Info                        { return o.fsObj }
func (o *stubUnknownSizeObject) Remote() string                     { return o.name }
func (o *stubUnknownSizeObject) String() string                     { return o.name }
func (o *stubUnknownSizeObject) ModTime(_ context.Context) time.Time { return time.Now().UTC() }
func (o *stubUnknownSizeObject) Size() int64                        { return -1 }
func (o *stubUnknownSizeObject) Hash(_ context.Context, _ hash.Type) (string, error) {
	return "", nil
}
func (o *stubUnknownSizeObject) Storable() bool                                            { return true }
func (o *stubUnknownSizeObject) SetModTime(_ context.Context, _ time.Time) error         { return nil }
func (o *stubUnknownSizeObject) Open(_ context.Context, _ ...fs.OpenOption) (io.ReadCloser, error) {
	return io.NopCloser(strings.NewReader(string(o.data))), nil
}
func (o *stubUnknownSizeObject) Update(_ context.Context, _ io.Reader, _ fs.ObjectInfo, _ ...fs.OpenOption) error {
	return nil
}
func (o *stubUnknownSizeObject) Remove(_ context.Context) error { return nil }

func resetMemForAudit(t *testing.T, ini string) *MemoryStorage {
	t.Helper()
	memStorageMu.Lock()
	prev := currentMemStorage
	mem := newMemoryStorage()
	if ini != "" {
		if err := mem.LoadFromIni(ini); err != nil {
			memStorageMu.Unlock()
			t.Fatalf("LoadFromIni failed: %v", err)
		}
	}
	currentMemStorage = mem
	config.SetData(mem)
	config.LoadedData()
	memStorageMu.Unlock()
	t.Cleanup(func() {
		memStorageMu.Lock()
		currentMemStorage = prev
		if prev != nil {
			config.SetData(prev)
			config.LoadedData()
		}
		memStorageMu.Unlock()
	})
	return mem
}

func TestHardAudit_ConcurrentFFIRaceHammer(t *testing.T) {
	rootDir := t.TempDir()
	_ = os.WriteFile(filepath.Join(rootDir, "alpha.txt"), []byte("hello"), 0600)
	_ = resetMemForAudit(t, fmt.Sprintf("[local_race]\ntype = local\nroot = %s\n", rootDir))

	const workers = 24
	var wg sync.WaitGroup
	wg.Add(workers)
	for i := 0; i < workers; i++ {
		go func(id int) {
			defer wg.Done()
			remoteName := fmt.Sprintf("r_%d", id)
			for iter := 0; iter < 10; iter++ {
				_ = SetRemoteConfigInternal(remoteName, "local", fmt.Sprintf(`{"root":%q}`, rootDir))
				_ = ExportConfigInMemoryInternal()
				_ = ListDirectoryInternal("local_race", "")
				tr := StartTransferInternal("local_race", "alpha.txt", "local_race", fmt.Sprintf("copy_%d_%d.txt", id, iter), false)
				if tr.Success {
					if job, ok := tr.Data.(TransferJob); ok {
						_ = GetTransferProgressInternal(job.ID)
						_ = CancelTransferInternal(job.ID)
					}
				}
				sr := StartSearchInternal(fmt.Sprintf(`{"remotes":["local_race"],"query":"alpha","max_results":10}`))
				if sr.Success {
					if snap, ok := sr.Data.(SearchStartResponse); ok {
						_ = GetSearchStatusSinceInternal(snap.JobID, 0)
						_ = CancelSearchInternal(snap.JobID)
						_ = ClearSearchInternal(snap.JobID)
					}
				}
				_ = DeleteRemoteInternal(remoteName)
			}
		}(i)
	}
	wg.Wait()
	// Drain background transfer/search goroutines before t.TempDir() cleanup runs
	// so late .partial file writes cannot race with os.RemoveAll(rootDir).
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		active := false
		globalTransferManager.mu.RLock()
		for _, job := range globalTransferManager.jobs {
			if job != nil && job.cancel != nil {
				active = true
				break
			}
		}
		globalTransferManager.mu.RUnlock()
		if !active {
			globalSearchManager.mu.RLock()
			for _, job := range globalSearchManager.jobs {
				if job != nil && job.cancel != nil {
					active = true
					break
				}
			}
			globalSearchManager.mu.RUnlock()
		}
		if !active {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	_ = LoadConfigInMemoryInternal(fmt.Sprintf("[local_race]\ntype = local\nroot = %s\n", rootDir))
}

func TestHardAudit_PathTraversalAndIDValidation(t *testing.T) {
	rootDir := t.TempDir()
	_ = resetMemForAudit(t, fmt.Sprintf("[local_scoped]\ntype = local\nroot = %s\n", rootDir))

	// makeFsTarget must NOT allow absolute prefix bypasses when explicit root is set.
	wantPrefix := "local_scoped:" + strings.TrimSuffix(rootDir, "/") + "/"
	for _, attempt := range []string{"/data/local/tmp/secret", "/mnt/usb/secret", "/storage/emulated/0/secret", "../../etc/passwd"} {
		got := makeFsTarget("local_scoped", attempt)
		if !strings.HasPrefix(got, wantPrefix) && got != "local_scoped:"+strings.TrimSuffix(rootDir, "/") {
			t.Fatalf("makeFsTarget escaped root for %q: got %q, want prefix %q", attempt, got, wantPrefix)
		}
	}

	// MoveItemInternal must reject moving a directory into itself or a child.
	moveResp := MoveItemInternal("local_scoped", "docs", "docs/sub", true)
	if moveResp.Success {
		t.Fatalf("expected MoveItemInternal dir-into-self to fail")
	}

	// Cloud resource ID validation
	for _, bad := range []string{"", ".", "..", "../admin", "a/b", "a\\b", "a\r\nb", "a\x00b", "a%2fb", "a%2eb", "a%5cb"} {
		if isValidCloudResourceID(bad) {
			t.Fatalf("expected isValidCloudResourceID(%q) == false", bad)
		}
	}
	for _, good := range []string{"1AbCdEfGhIjKlMnOp", "0123456789ABCDEF!123", "repo-uuid-1234"} {
		if !isValidCloudResourceID(good) {
			t.Fatalf("expected isValidCloudResourceID(%q) == true", good)
		}
	}

	// Header token validation
	if isValidHeaderToken("abc\r\nX-Injected: 1") || isValidHeaderToken("bad token") || isValidHeaderToken("") {
		t.Fatalf("expected invalid header tokens to be rejected")
	}
	if !isValidHeaderToken("0-AbCdEf_1234") {
		t.Fatalf("expected valid header token to pass")
	}

	// normalizeSecureAPIBaseURL
	if _, err := normalizeSecureAPIBaseURL("http://evil.example.com/api"); err == nil {
		t.Fatalf("expected non-loopback http:// URL to be rejected")
	}
	if got, err := normalizeSecureAPIBaseURL("https://user:pass@api.example.com/base/"); err != nil || got != "https://api.example.com/base" {
		t.Fatalf("expected userinfo stripped https URL, got %q err=%v", got, err)
	}
	if got, err := normalizeSecureAPIBaseURL("http://127.0.0.1:9999/test/"); err != nil || got != "http://127.0.0.1:9999/test" {
		t.Fatalf("expected loopback http:// URL allowed, got %q err=%v", got, err)
	}

	// safeSharedFileName
	cases := map[string]string{
		"report.txt:secret":   "report.txtsecret",
		"evil\u202Etxt.exe":   "eviltxt.exe",
		"trailing. . . ":      "trailing",
		"CON.txt":             "_CON.txt",
		"NUL":                 "_NUL",
		"COM1":                "_COM1",
		"bad\x00\x07name.pdf": "badname.pdf",
		"..":                  "shared_file",
	}
	for in, want := range cases {
		if got := safeSharedFileName(in); got != want {
			t.Fatalf("safeSharedFileName(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestHardAudit_ScopedLinuxOSTrashSecurity(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux-only OS Trash test")
	}

	tmpBase := t.TempDir()
	xdgData := filepath.Join(tmpBase, "xdg_data")
	mountRoot := filepath.Join(tmpBase, "mount")
	outsideRoot := filepath.Join(tmpBase, "outside")
	trashFiles := filepath.Join(xdgData, "Trash", "files")
	trashInfo := filepath.Join(xdgData, "Trash", "info")
	for _, d := range []string{mountRoot, outsideRoot, trashFiles, trashInfo} {
		if err := os.MkdirAll(d, 0700); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("XDG_DATA_HOME", xdgData)

	// In-root trashed item (with trailing space in name)
	inID := "in_item "
	inTarget := filepath.Join(mountRoot, "in_item ")
	_ = os.WriteFile(filepath.Join(trashFiles, inID), []byte("inside"), 0600)
	_ = os.WriteFile(
		filepath.Join(trashInfo, inID+".trashinfo"),
		[]byte(fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=2026-12-29T12:34:56\n", inTarget)),
		0600,
	)

	// Out-of-root trashed item (must NOT be listed, restored, deleted, or emptied!)
	outID := "out_item"
	outTarget := filepath.Join(outsideRoot, "keep_me.txt")
	_ = os.WriteFile(filepath.Join(trashFiles, outID), []byte("outside-secret"), 0600)
	_ = os.WriteFile(
		filepath.Join(trashInfo, outID+".trashinfo"),
		[]byte(fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=2026-12-29T12:34:56\n", outTarget)),
		0600,
	)

	// Trailing space preserved by parseTrashInfoFile
	orig, _, err := parseTrashInfoFile([]byte("[Trash Info]\nPath=/tmp/file \nDeletionDate=2026-12-29T12:34:56\r\n"))
	if err != nil || orig != "/tmp/file " {
		t.Fatalf("parseTrashInfoFile lost trailing space: orig=%q err=%v", orig, err)
	}

	_ = resetMemForAudit(t, fmt.Sprintf("[scoped_local]\ntype = local\nroot = %s\n", mountRoot))

	listResp := ListTrashInternal("scoped_local")
	if !listResp.Success {
		t.Fatalf("ListTrashInternal failed: %s", listResp.Error)
	}
	listData := listResp.Data.(TrashListResponse)
	if len(listData.Items) != 1 || listData.Items[0].ID != inID {
		t.Fatalf("expected only in-root item %q, got %+v", inID, listData.Items)
	}

	// Out-of-root delete/restore must be refused.
	if resp := DeleteTrashItemInternal("scoped_local", outID); resp.Success {
		t.Fatalf("expected DeleteTrashItemInternal on out-of-root item to fail")
	}
	if resp := RestoreTrashItemInternal("scoped_local", outID, outTarget); resp.Success {
		t.Fatalf("expected RestoreTrashItemInternal on out-of-root item to fail")
	}

	// Symlink escape on restore destination must be refused.
	symLinkPath := filepath.Join(mountRoot, "sym_escape")
	_ = os.Symlink(outsideRoot, symLinkPath)
	symID := "sym_item"
	_ = os.WriteFile(filepath.Join(trashFiles, symID), []byte("evil"), 0600)
	_ = os.WriteFile(
		filepath.Join(trashInfo, symID+".trashinfo"),
		[]byte(fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=2026-12-29T12:34:56\n", filepath.Join(symLinkPath, "pwned.txt"))),
		0600,
	)
	if resp := RestoreTrashItemInternal("scoped_local", symID, filepath.Join(symLinkPath, "pwned.txt")); resp.Success {
		t.Fatalf("expected symlink escape restore to fail")
	}

	// EmptyTrashInternal must remove ONLY in-root items and leave out_item intact.
	if resp := EmptyTrashInternal("scoped_local"); !resp.Success {
		t.Fatalf("EmptyTrashInternal failed: %s", resp.Error)
	}
	if _, err := os.Stat(filepath.Join(trashFiles, outID)); err != nil {
		t.Fatalf("EmptyTrashInternal deleted out-of-root OS trash file!")
	}
	if _, err := os.Stat(filepath.Join(trashFiles, inID)); !os.IsNotExist(err) {
		t.Fatalf("EmptyTrashInternal did not delete in-root trash file")
	}
}

func TestHardAudit_MediaStreamSecurityAndConcurrency(t *testing.T) {
	baseURL, err := globalMediaStreams.ensureStarted()
	if err != nil {
		t.Fatalf("ensureStarted failed: %v", err)
	}

	// HTML/SVG MIME must be coerced to application/octet-stream.
	if got := inferMediaMimeType("page.html", "text/html"); got != "application/octet-stream" {
		t.Fatalf("expected text/html coerced, got %q", got)
	}
	if got := inferMediaMimeType("icon.svg", "image/svg+xml"); got != "application/octet-stream" {
		t.Fatalf("expected image/svg+xml coerced, got %q", got)
	}
	if got := inferMediaMimeType("clip.mp4", ""); got != "video/mp4" {
		t.Fatalf("expected video/mp4, got %q", got)
	}

	payload := []byte("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
	localDir := t.TempDir()
	localPath := filepath.Join(localDir, "stream.mp4")
	_ = os.WriteFile(localPath, payload, 0600)
	_ = resetMemForAudit(t, fmt.Sprintf("[local_stream]\ntype = local\nroot = %s\n", localDir))

	// DNS rebinding Host rejection
	startResp := StartMediaStreamInternal(`{"remote":"local_stream","file_path":"stream.mp4","file_name":"stream.mp4"}`)
	if !startResp.Success {
		t.Fatalf("StartMediaStreamInternal failed: %s", startResp.Error)
	}
	res := startResp.Data.(MediaStreamResult)
	defer StopMediaStreamInternal(res.StreamID)

	badHostReq, _ := http.NewRequest(http.MethodGet, res.URL, nil)
	badHostReq.Host = "evil.com"
	badResp, err := http.DefaultClient.Do(badHostReq)
	if err != nil {
		t.Fatal(err)
	}
	badResp.Body.Close()
	if badResp.StatusCode != http.StatusForbidden {
		t.Fatalf("expected 403 for evil Host header, got %d", badResp.StatusCode)
	}

	// Security headers + 16 concurrent Range requests
	var wg sync.WaitGroup
	wg.Add(16)
	for i := 0; i < 16; i++ {
		go func(idx int) {
			defer wg.Done()
			start := idx * 2
			end := start + 5
			req, _ := http.NewRequest(http.MethodGet, res.URL, nil)
			req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", start, end))
			resp, reqErr := http.DefaultClient.Do(req)
			if reqErr != nil {
				t.Errorf("range request failed: %v", reqErr)
				return
			}
			defer resp.Body.Close()
			if resp.Header.Get("X-Content-Type-Options") != "nosniff" ||
				resp.Header.Get("X-Frame-Options") != "DENY" ||
				resp.Header.Get("Cache-Control") != "no-store" ||
				resp.Header.Get("Content-Security-Policy") == "" {
				t.Errorf("missing security headers: %v", resp.Header)
				return
			}
			body, _ := io.ReadAll(resp.Body)
			if resp.StatusCode != http.StatusPartialContent || string(body) != string(payload[start:end+1]) {
				t.Errorf("range mismatch: status=%d got=%q want=%q", resp.StatusCode, string(body), string(payload[start:end+1]))
			}
		}(i)
	}
	wg.Wait()

	// Unknown-size (size < 0) object streams directly without Seek/ServeContent failure.
	fRoot, err := fs.NewFs(context.Background(), localDir)
	if err != nil {
		t.Fatal(err)
	}
	tok, _ := generateStreamToken()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	sess := &mediaStreamSession{
		id:            "unknown_size_test",
		token:         tok,
		remote:        "local_stream",
		fileName:      "live.bin",
		mimeType:      "application/octet-stream",
		size:          -1,
		supportsRange: false,
		ctx:           ctx,
		cancel:        cancel,
		obj:           &stubUnknownSizeObject{fsObj: fRoot, name: "live.bin", data: []byte("streamed-unknown")},
	}
	globalMediaStreams.registerSession(sess)
	defer globalMediaStreams.stopSession(sess.id)

	uResp, err := http.Get(fmt.Sprintf("%s/stream/%s/live.bin", baseURL, tok))
	if err != nil {
		t.Fatal(err)
	}
	defer uResp.Body.Close()
	body, _ := io.ReadAll(uResp.Body)
	if uResp.StatusCode != http.StatusOK || string(body) != "streamed-unknown" {
		t.Fatalf("unknown-size stream failed: status=%d body=%q", uResp.StatusCode, string(body))
	}
}

func TestHardAudit_TrashEncodingsManagedTrashAndSearch(t *testing.T) {
	// PikPak composite ID round-trip
	ppRef, _ := json.Marshal(pikpakTrashRef{ID: "pp-123", Path: "My Pack/movie.mp4"})
	ppID := pikpakTrashIDPrefix + base64.RawURLEncoding.EncodeToString(ppRef)
	gotPP := decodePikPakTrashRef(ppID)
	if gotPP.ID != "pp-123" || gotPP.Path != "My Pack/movie.mp4" {
		t.Fatalf("pikpak decode mismatch: %+v", gotPP)
	}

	// Seafile base64url JSON with pipe characters in filename + legacy fallback
	sfRef, _ := json.Marshal(seafileTrashRef{
		RepoID:    "repo-1",
		CommitID:  "commit-9",
		ParentDir: "/docs",
		ObjName:   "a|b|c.txt",
		IsDir:     false,
	})
	sfID := seafileTrashIDPrefix + base64.RawURLEncoding.EncodeToString(sfRef)
	gotSF, err := decodeSeafileTrashRef(sfID)
	if err != nil || gotSF.ObjName != "a|b|c.txt" || gotSF.RepoID != "repo-1" {
		t.Fatalf("seafile decode mismatch: %+v err=%v", gotSF, err)
	}
	legacySF, err := decodeSeafileTrashRef("repo-2|commit-2|/sub|legacy.txt|0")
	if err != nil || legacySF.ObjName != "legacy.txt" || legacySF.RepoID != "repo-2" {
		t.Fatalf("seafile legacy decode mismatch: %+v err=%v", legacySF, err)
	}

	// Managed trash: write meta before move, concurrent list of 20 items, restore
	localDir := t.TempDir()
	_ = resetMemForAudit(t, fmt.Sprintf("[managed_local]\ntype = local\nroot = %s\n", localDir))
	fRoot, err := fs.NewFs(context.Background(), localDir)
	if err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 20; i++ {
		name := fmt.Sprintf("item_%02d.txt", i)
		info := object.NewStaticObjectInfo(name, time.Now(), int64(len(name)), true, nil, fRoot)
		if _, err := fRoot.Put(context.Background(), strings.NewReader(name), info); err != nil {
			t.Fatal(err)
		}
		resp := moveToManagedTrash(context.Background(), fRoot, "managed_local", name)
		if !resp.Success {
			t.Fatalf("moveToManagedTrash(%s) failed: %s", name, resp.Error)
		}
	}
	listed, err := listManagedTrashItems(context.Background(), "managed_local", "local")
	if err != nil || len(listed.Items) != 20 {
		t.Fatalf("expected 20 managed trash items, got %d err=%v", len(listed.Items), err)
	}
	if err := restoreManagedTrashItem(context.Background(), "managed_local", listed.Items[0].ID); err != nil {
		t.Fatalf("restoreManagedTrashItem failed: %v", err)
	}

	// SearchRequest with omitted max_size (0) must match non-empty files!
	_ = os.WriteFile(filepath.Join(localDir, "big_match.txt"), []byte("non-empty-content"), 0600)
	_ = os.WriteFile(filepath.Join(localDir, "empty_match.txt"), []byte{}, 0600)
	sr := StartSearchInternal(`{"remotes":["managed_local"],"query":"match","max_results":20}`)
	if !sr.Success {
		t.Fatalf("StartSearchInternal failed: %s", sr.Error)
	}
	startData := sr.Data.(SearchStartResponse)
	var finalSnap SearchJobSnapshot
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		st := GetSearchStatusSinceInternal(startData.JobID, 0)
		if st.Success {
			finalSnap = st.Data.(SearchJobSnapshot)
			if finalSnap.Status == "completed" || finalSnap.Status == "failed" {
				break
			}
		}
		time.Sleep(25 * time.Millisecond)
	}
	if finalSnap.Status != "completed" || len(finalSnap.Results) < 2 {
		t.Fatalf("expected search with omitted max_size to return >=2 files, got status=%s results=%d", finalSnap.Status, len(finalSnap.Results))
	}

	// ClearSearchInternal must remove job ID from globalSearchManager.jobOrder
	_ = ClearSearchInternal(startData.JobID)
	globalSearchManager.mu.RLock()
	for _, id := range globalSearchManager.jobOrder {
		if id == startData.JobID {
			globalSearchManager.mu.RUnlock()
			t.Fatalf("ClearSearchInternal left %q in jobOrder", startData.JobID)
		}
	}
	globalSearchManager.mu.RUnlock()

	// Ensure shared endpoints reject traversal IDs without making external calls.
	if resp := GetWebOpenURLInternal("local_none", "a.txt", "../../admin", ""); resp.Success && resp.Data != nil {
		// No remote registered; verify Drive ID rejection directly via drive remote.
		_ = url.PathEscape("x")
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected outbound HTTP request for invalid ID: %s", r.URL.Path)
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()
	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevDrive }()
	_ = resetMemForAudit(t, "[gdrv_bad]\ntype = drive\ntoken = {\"access_token\":\"x\"}\n")
	if resp := GetWebOpenURLInternal("gdrv_bad", "", "../../admin", ""); resp.Success {
		t.Fatalf("expected GetWebOpenURLInternal to reject traversal Drive ID")
	}
}
