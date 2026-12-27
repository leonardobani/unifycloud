package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/rclone/rclone/fs/config/obscure"
)

func waitForSharedTransferDone(t *testing.T, jobID string) *TransferJob {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		resp := GetTransferProgressInternal(jobID)
		if !resp.Success {
			t.Fatalf("GetTransferProgress failed: %s", resp.Error)
		}
		j := resp.Data.(*TransferJob)
		if j.Status == "completed" || j.Status == "failed" || j.Status == "cancelled" {
			return j
		}
		time.Sleep(15 * time.Millisecond)
	}
	t.Fatalf("transfer job %s timed out", jobID)
	return nil
}

func waitForSharedSearchDone(t *testing.T, jobID string) SearchJobSnapshot {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		resp := GetSearchStatusInternal(jobID)
		if !resp.Success {
			t.Fatalf("GetSearchStatus failed: %s", resp.Error)
		}
		snap := resp.Data.(SearchJobSnapshot)
		if snap.Status == "completed" || snap.Status == "failed" || snap.Status == "cancelled" {
			return snap
		}
		time.Sleep(15 * time.Millisecond)
	}
	t.Fatalf("search job %s timed out", jobID)
	return SearchJobSnapshot{}
}

func TestListSharedWithMe_GoogleDrive_RootSubfolderAndShortcut(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-access-token" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		q := r.URL.Query().Get("q")
		switch {
		case strings.Contains(q, "sharedWithMe=true"):
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"files": []map[string]interface{}{
					{
						"id":               "shortcut_1",
						"name":             "Team Assets",
						"mimeType":         "application/vnd.google-apps.shortcut",
						"sharedWithMeTime": "2026-12-01T10:00:00Z",
						"sharingUser":      map[string]string{"displayName": "Alice Smith", "emailAddress": "alice@example.com"},
						"capabilities":     map[string]bool{"canEdit": true},
						"shortcutDetails": map[string]string{
							"targetId":       "real_folder_42",
							"targetMimeType": "application/vnd.google-apps.folder",
						},
					},
					{
						"id":               "gdoc_1",
						"name":             "Q4 Roadmap",
						"mimeType":         "application/vnd.google-apps.document",
						"sharedWithMeTime": "2026-12-02T12:00:00Z",
						"webViewLink":      "https://docs.google.com/document/d/gdoc_1/edit",
						"owners":           []map[string]string{{"displayName": "Bob"}},
					},
				},
			})
		case strings.Contains(q, "'real_folder_42' in parents"):
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"files": []map[string]interface{}{
					{
						"id":           "pdf_99",
						"name":         "Proposal.pdf",
						"mimeType":     "application/pdf",
						"size":         "2048",
						"modifiedTime": "2026-12-03T09:00:00Z",
						"webViewLink":  "https://drive.google.com/file/d/pdf_99/view",
					},
				},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_gdrive_shared", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_gdrive_shared")

	// 1. Root shared listing resolves shortcut to folder & flags native Google Doc.
	rootResp := ListSharedWithMeInternal(sharedRemotePrefix+"test_gdrive_shared", "", "", "")
	if !rootResp.Success {
		t.Fatalf("expected root shared list success, got: %s", rootResp.Error)
	}
	res := rootResp.Data.(SharedListResponse)
	if len(res.Items) != 2 {
		t.Fatalf("expected 2 root shared items, got %d", len(res.Items))
	}
	if !res.Items[0].IsDir || res.Items[0].ID != "real_folder_42" || res.Items[0].SharedBy != "Alice Smith" || !res.Items[0].CanWrite {
		t.Fatalf("unexpected shortcut folder item: %+v", res.Items[0])
	}
	if !res.Items[1].IsGoogleNativeDoc || res.Items[1].WebURL != "https://docs.google.com/document/d/gdoc_1/edit" {
		t.Fatalf("unexpected google doc item: %+v", res.Items[1])
	}

	// 2. Drill into resolved folder ID.
	subResp := ListSharedWithMeInternal("test_gdrive_shared", "real_folder_42", "", "Team Assets")
	if !subResp.Success {
		t.Fatalf("expected subfolder shared list success, got: %s", subResp.Error)
	}
	sub := subResp.Data.(SharedListResponse)
	if len(sub.Items) != 1 || sub.Items[0].Path != "Team Assets/Proposal.pdf" || sub.Items[0].Size != 2048 {
		t.Fatalf("unexpected subfolder items: %+v", sub.Items)
	}
}

func TestListSharedWithMe_OneDrive_RootSubfolderAndRemoteDrivePropagation(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-access-token" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		switch r.URL.Path {
		case "/v1.0/me/drive/sharedWithMe":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"value": []map[string]interface{}{
					{
						"id":   "local_wrapper_1",
						"name": "Client Deliverables",
						"remoteItem": map[string]interface{}{
							"id":              "remote_folder_77",
							"name":            "Client Deliverables",
							"webUrl":          "https://onedrive.live.com/folder/77",
							"folder":          map[string]int{"childCount": 3},
							"parentReference": map[string]string{"driveId": "owner_drive_abc"},
							"shared": map[string]interface{}{
								"sharedDateTime": "2026-12-04T08:00:00Z",
								"sharedBy": map[string]interface{}{
									"user": map[string]string{"displayName": "Clara Rossi"},
								},
							},
						},
					},
				},
			})
		case "/v1.0/drives/owner_drive_abc/items/remote_folder_77/children":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"value": []map[string]interface{}{
					{
						"id":                   "child_docx_5",
						"name":                 "Budget.docx",
						"size":                 4096,
						"lastModifiedDateTime": "2026-12-05T10:30:00Z",
						"webUrl":               "https://onedrive.live.com/edit.aspx?resid=child_docx_5",
						"file":                 map[string]string{"mimeType": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"},
					},
				},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevGlobal := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = srv.URL
	defer func() { oneDriveGraphBase["global"] = prevGlobal }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_od_shared", map[string]string{
		"type":  "onedrive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_od_shared")

	rootResp := ListSharedWithMeInternal("test_od_shared", "", "", "")
	if !rootResp.Success {
		t.Fatalf("onedrive shared root failed: %s", rootResp.Error)
	}
	root := rootResp.Data.(SharedListResponse)
	if len(root.Items) != 1 || root.Items[0].RemoteDriveID != "owner_drive_abc" || root.Items[0].ID != "remote_folder_77" || root.Items[0].SharedBy != "Clara Rossi" {
		t.Fatalf("unexpected OneDrive root item: %+v", root.Items)
	}

	subResp := ListSharedWithMeInternal("test_od_shared", "remote_folder_77", "owner_drive_abc", "Client Deliverables")
	if !subResp.Success {
		t.Fatalf("onedrive shared subfolder failed: %s", subResp.Error)
	}
	sub := subResp.Data.(SharedListResponse)
	if len(sub.Items) != 1 || sub.Items[0].RemoteDriveID != "owner_drive_abc" || sub.Items[0].Name != "Budget.docx" {
		t.Fatalf("unexpected OneDrive child item: %+v", sub.Items)
	}
}

func TestListSharedWithMe_Dropbox_FoldersFilesAndMissingScope(t *testing.T) {
	missingScope := false
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if missingScope {
			w.WriteHeader(http.StatusBadRequest)
			_, _ = w.Write([]byte(`{"error_summary":"missing_scope/..."}`))
			return
		}
		switch r.URL.Path {
		case "/2/sharing/list_folders":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"entries": []map[string]interface{}{
					{
						"shared_folder_id": "sf_1",
						"name":             "Design Shared",
						"path_lower":       "/design shared",
						"preview_url":      "https://www.dropbox.com/sh/1",
						"access_type":      map[string]string{".tag": "editor"},
					},
				},
			})
		case "/2/sharing/list_received_files":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"entries": []map[string]interface{}{
					{
						"id":                  "id:file_9",
						"name":                "Deck.pdf",
						"path_lower":          "",
						"preview_url":         "https://www.dropbox.com/scl/fi/9",
						"owner_display_names": []string{"Marco"},
						"access_type":         map[string]string{".tag": "viewer"},
					},
				},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevBase := dropboxAPIBaseURL
	dropboxAPIBaseURL = srv.URL
	defer func() { dropboxAPIBaseURL = prevBase }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_dbx_shared", map[string]string{
		"type":  "dropbox",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_dbx_shared")

	resp := ListSharedWithMeInternal("test_dbx_shared", "", "", "")
	if !resp.Success {
		t.Fatalf("dropbox shared failed: %s", resp.Error)
	}
	res := resp.Data.(SharedListResponse)
	if len(res.Items) != 2 {
		t.Fatalf("expected 2 Dropbox shared entries, got %d", len(res.Items))
	}
	if !res.Items[0].IsMounted || res.Items[0].Path != "design shared" || !res.Items[0].CanWrite {
		t.Fatalf("unexpected Dropbox folder: %+v", res.Items[0])
	}
	if res.Items[1].IsMounted || res.Items[1].SharedBy != "Marco" || res.Items[1].CanWrite {
		t.Fatalf("unexpected Dropbox file: %+v", res.Items[1])
	}

	// Missing sharing.read scope produces clean non-fatal warning.
	missingScope = true
	warnResp := ListSharedWithMeInternal("test_dbx_shared", "", "", "")
	if !warnResp.Success {
		t.Fatalf("expected non-fatal warning on missing_scope, got error: %s", warnResp.Error)
	}
	warnRes := warnResp.Data.(SharedListResponse)
	if !strings.Contains(warnRes.Warning, "sharing.read") {
		t.Fatalf("expected sharing.read warning, got %+v", warnRes)
	}
}

func TestListSharedWithMe_NextcloudOCSAndSupportsSharedFlag(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		user, pass, ok := r.BasicAuth()
		if !ok || user != "alice" || pass != "pw123" || r.Header.Get("OCS-APIRequest") != "true" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		if r.URL.Path != "/nextcloud/ocs/v2.php/apps/files_sharing/api/v1/shares" {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]interface{}{
			"ocs": map[string]interface{}{
				"data": []map[string]interface{}{
					{
						"id":                101,
						"item_type":         "folder",
						"path":              "/Shared/Invoices",
						"displayname_owner": "Elena",
						"stime":             1733000000,
						"permissions":       19,
					},
				},
			},
		})
	}))
	defer srv.Close()

	obPass, err := obscure.Obscure("pw123")
	if err != nil {
		t.Fatal(err)
	}

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_nc_shared", map[string]string{
		"type":   "webdav",
		"vendor": "nextcloud",
		"url":    srv.URL + "/nextcloud/remote.php/dav/files/alice/",
		"user":   "alice",
		"pass":   obPass,
	})
	mem.ReplaceSection("test_s3_noshare", map[string]string{
		"type": "s3",
	})
	defer mem.DeleteSection("test_nc_shared")
	defer mem.DeleteSection("test_s3_noshare")

	// Check ListRemotesInternal sets SupportsShared accurately.
	remotesResp := ListRemotesInternal()
	if !remotesResp.Success {
		t.Fatalf("ListRemotesInternal failed: %s", remotesResp.Error)
	}
	var ncFound, s3Found bool
	for _, r := range remotesResp.Data.([]RemoteInfo) {
		if r.Name == "test_nc_shared" {
			ncFound = true
			if !r.SupportsShared {
				t.Fatal("expected Nextcloud webdav remote to report SupportsShared=true")
			}
		}
		if r.Name == "test_s3_noshare" {
			s3Found = true
			if r.SupportsShared {
				t.Fatal("expected S3 remote to report SupportsShared=false")
			}
		}
	}
	if !ncFound || !s3Found {
		t.Fatalf("missing test remotes in ListRemotesInternal (nc=%v, s3=%v)", ncFound, s3Found)
	}

	resp := ListSharedWithMeInternal("test_nc_shared", "", "", "")
	if !resp.Success {
		t.Fatalf("nextcloud shared failed: %s", resp.Error)
	}
	res := resp.Data.(SharedListResponse)
	if len(res.Items) != 1 || res.Items[0].Path != "Shared/Invoices" || res.Items[0].SharedBy != "Elena" || !res.Items[0].CanWrite {
		t.Fatalf("unexpected Nextcloud shared items: %+v", res.Items)
	}
}

func TestGetWebOpenURL_GoogleDriveAndOneDrive(t *testing.T) {
	driveSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/drive/v3/files/doc_abc" {
			_ = json.NewEncoder(w).Encode(map[string]string{
				"webViewLink": "https://docs.google.com/document/d/doc_abc/edit",
				"mimeType":    "application/vnd.google-apps.document",
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer driveSrv.Close()

	odSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/v1.0/drives/drv_9/items/item_5" {
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"webUrl": "https://onedrive.live.com/edit?id=item_5",
				"file":   map[string]string{"mimeType": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer odSrv.Close()

	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = driveSrv.URL
	defer func() { driveAPIBaseURL = prevDrive }()

	prevOD := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = odSrv.URL
	defer func() { oneDriveGraphBase["global"] = prevOD }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_web_drive", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	mem.ReplaceSection("test_web_od", map[string]string{
		"type":     "onedrive",
		"drive_id": "drv_9",
		"token":    validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_web_drive")
	defer mem.DeleteSection("test_web_od")

	dResp := GetWebOpenURLInternal("test_web_drive", "Specs.gdoc", "doc_abc", "")
	if !dResp.Success || dResp.Data.(WebOpenURLResult).URL != "https://docs.google.com/document/d/doc_abc/edit" {
		t.Fatalf("unexpected Drive web URL response: %+v", dResp)
	}

	oResp := GetWebOpenURLInternal("test_web_od", "Budget.docx", "item_5", "")
	if !oResp.Success || oResp.Data.(WebOpenURLResult).URL != "https://onedrive.live.com/edit?id=item_5" {
		t.Fatalf("unexpected OneDrive web URL response: %+v", oResp)
	}
}

func TestStartSharedTransfer_DriveExportAndOneDriveRedirectStrip(t *testing.T) {
	var cdnSawAuth string
	cdnSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		cdnSawAuth = r.Header.Get("Authorization")
		_, _ = w.Write([]byte("ONEDRIVE-DOCX-CONTENT"))
	}))
	defer cdnSrv.Close()

	driveSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/drive/v3/files/gdoc_export_1/export" {
			_, _ = w.Write([]byte("EXPORTED-DOCX-BYTES"))
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer driveSrv.Close()

	odSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/v1.0/drives/owner_drv/items/od_item_1/content" {
			http.Redirect(w, r, cdnSrv.URL+"/file.docx", http.StatusFound)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer odSrv.Close()

	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = driveSrv.URL
	defer func() { driveAPIBaseURL = prevDrive }()

	prevOD := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = odSrv.URL
	defer func() { oneDriveGraphBase["global"] = prevOD }()

	tmpDir := t.TempDir()
	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_dl_drive", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	mem.ReplaceSection("test_dl_od", map[string]string{
		"type":  "onedrive",
		"token": validTestOAuthTokenJSON(),
	})
	mem.ReplaceSection("test_dst_local", map[string]string{
		"type": "local",
		"root": tmpDir,
	})
	defer mem.DeleteSection("test_dl_drive")
	defer mem.DeleteSection("test_dl_od")
	defer mem.DeleteSection("test_dst_local")

	// 1. Export Google Doc to local file.
	localOut := filepath.Join(tmpDir, "Roadmap.docx")
	req1, _ := json.Marshal(SharedTransferRequest{
		Remote:     sharedRemotePrefix + "test_dl_drive",
		RemoteType: "drive",
		ItemID:     "gdoc_export_1",
		ItemName:   "Roadmap.docx",
		MimeType:   "application/vnd.google-apps.document",
		DstRemote:  "",
		DstPath:    localOut,
	})
	start1 := StartSharedTransferInternal(string(req1))
	if !start1.Success {
		t.Fatalf("start drive export failed: %s", start1.Error)
	}
	done1 := waitForSharedTransferDone(t, start1.Data.(*TransferJob).ID)
	if done1.Status != "completed" {
		t.Fatalf("expected completed drive export, got %+v", done1)
	}
	got1, err := os.ReadFile(localOut)
	if err != nil || string(got1) != "EXPORTED-DOCX-BYTES" {
		t.Fatalf("unexpected exported file content: %q (err=%v)", string(got1), err)
	}

	// 2. Copy OneDrive shared file to another rclone remote (local remote) verifying CDN Auth strip.
	req2, _ := json.Marshal(SharedTransferRequest{
		Remote:        sharedRemotePrefix + "test_dl_od",
		RemoteType:    "onedrive",
		ItemID:        "od_item_1",
		RemoteDriveID: "owner_drv",
		ItemName:      "Report.docx",
		DstRemote:     "test_dst_local",
		DstPath:       "Copied/Report.docx",
	})
	start2 := StartSharedTransferInternal(string(req2))
	if !start2.Success {
		t.Fatalf("start onedrive copy failed: %s", start2.Error)
	}
	done2 := waitForSharedTransferDone(t, start2.Data.(*TransferJob).ID)
	if done2.Status != "completed" {
		t.Fatalf("expected completed onedrive copy, got %+v", done2)
	}
	if cdnSawAuth != "" {
		t.Fatalf("expected Authorization header stripped on CDN redirect, got %q", cdnSawAuth)
	}
	got2, err := os.ReadFile(filepath.Join(tmpDir, "Copied", "Report.docx"))
	if err != nil || string(got2) != "ONEDRIVE-DOCX-CONTENT" {
		t.Fatalf("unexpected copied remote file content: %q (err=%v)", string(got2), err)
	}
}

func TestGlobalSearch_SharedVirtualRemotesOnly(t *testing.T) {
	driveSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query().Get("q")
		if strings.Contains(q, "sharedWithMe=true") {
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"files": []map[string]interface{}{
					{
						"id":       "fld_1",
						"name":     "Taxes",
						"mimeType": "application/vnd.google-apps.folder",
					},
				},
			})
			return
		}
		if strings.Contains(q, "'fld_1' in parents") {
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"files": []map[string]interface{}{
					{
						"id":          "inv_1",
						"name":        "Invoice_2026.pdf",
						"mimeType":    "application/pdf",
						"size":        "1500",
						"webViewLink": "https://drive.google.com/file/d/inv_1/view",
						"owners":      []map[string]string{{"displayName": "Accountant"}},
					},
				},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer driveSrv.Close()

	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = driveSrv.URL
	defer func() { driveAPIBaseURL = prevDrive }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_search_gdrive", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_search_gdrive")

	reqJSON, _ := json.Marshal(SearchRequest{
		Remotes:     []string{sharedRemotePrefix + "test_search_gdrive"},
		Query:       "invoice",
		Extensions:  []string{"pdf"},
		MinSize:     -1,
		MaxSize:     -1,
		IncludeDirs: false,
	})
	startResp := StartSearchInternal(string(reqJSON))
	if !startResp.Success {
		t.Fatalf("StartSearchInternal failed: %s", startResp.Error)
	}
	jobID := startResp.Data.(SearchStartResponse).JobID
	snap := waitForSharedSearchDone(t, jobID)
	if snap.Status != "completed" {
		t.Fatalf("expected completed search, got %+v", snap)
	}
	if len(snap.Results) != 1 {
		t.Fatalf("expected 1 matching shared PDF, got %d (%+v)", len(snap.Results), snap.Results)
	}
	hit := snap.Results[0]
	if hit.Remote != sharedRemotePrefix+"test_search_gdrive" || hit.Path != "Taxes/Invoice_2026.pdf" || hit.ID != "inv_1" || hit.SharedBy != "Accountant" {
		t.Fatalf("unexpected shared search hit: %+v", hit)
	}
}

func TestGlobalSearch_AllDrivesStartInParallel(t *testing.T) {
	const driveCount = 5
	arrived := make(chan struct{}, driveCount)
	release := make(chan struct{})
	var inFlight int64
	var maxInFlight int64

	driveSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		cur := atomic.AddInt64(&inFlight, 1)
		for {
			prev := atomic.LoadInt64(&maxInFlight)
			if cur <= prev || atomic.CompareAndSwapInt64(&maxInFlight, prev, cur) {
				break
			}
		}
		arrived <- struct{}{}
		select {
		case <-release:
		case <-r.Context().Done():
			atomic.AddInt64(&inFlight, -1)
			return
		}
		atomic.AddInt64(&inFlight, -1)
		_ = json.NewEncoder(w).Encode(map[string]interface{}{
			"files": []map[string]interface{}{
				{
					"id":       "f_parallel",
					"name":     "ParallelMatch.pdf",
					"mimeType": "application/pdf",
					"size":     "128",
				},
			},
		})
	}))
	defer driveSrv.Close()

	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = driveSrv.URL
	defer func() { driveAPIBaseURL = prevDrive }()

	mem := ensureMemStorageInstalled()
	targets := make([]string, 0, driveCount)
	for i := 0; i < driveCount; i++ {
		name := fmt.Sprintf("test_parallel_drv_%d", i)
		mem.ReplaceSection(name, map[string]string{
			"type":  "drive",
			"token": validTestOAuthTokenJSON(),
		})
		defer mem.DeleteSection(name)
		targets = append(targets, sharedRemotePrefix+name)
	}

	reqJSON, _ := json.Marshal(SearchRequest{
		Remotes:     targets,
		Query:       "ParallelMatch",
		MinSize:     -1,
		MaxSize:     -1,
		IncludeDirs: false,
	})
	startResp := StartSearchInternal(string(reqJSON))
	if !startResp.Success {
		t.Fatalf("StartSearchInternal failed: %s", startResp.Error)
	}
	jobID := startResp.Data.(SearchStartResponse).JobID

	// Wait until ALL 5 drives are actively in-flight simultaneously (would deadlock if capped at 3).
	deadline := time.After(5 * time.Second)
	for i := 0; i < driveCount; i++ {
		select {
		case <-arrived:
		case <-deadline:
			close(release)
			t.Fatalf("timed out waiting for all %d drives to start in parallel (arrived=%d, maxInFlight=%d)", driveCount, i, atomic.LoadInt64(&maxInFlight))
		}
	}

	// Verify snapshot reports all 5 active remotes while scanning.
	midResp := GetSearchStatusInternal(jobID)
	if !midResp.Success {
		close(release)
		t.Fatalf("GetSearchStatusInternal failed: %s", midResp.Error)
	}
	midSnap := midResp.Data.(SearchJobSnapshot)
	if len(midSnap.ActiveRemotes) != driveCount {
		close(release)
		t.Fatalf("expected %d active_remotes while scanning, got %d (%v)", driveCount, len(midSnap.ActiveRemotes), midSnap.ActiveRemotes)
	}

	close(release)
	finalSnap := waitForSharedSearchDone(t, jobID)
	if finalSnap.Status != "completed" {
		t.Fatalf("expected completed status, got %+v", finalSnap)
	}
	if len(finalSnap.Results) != driveCount {
		t.Fatalf("expected %d results from parallel drives, got %d", driveCount, len(finalSnap.Results))
	}
	if len(finalSnap.ActiveRemotes) != 0 {
		t.Fatalf("expected 0 active_remotes after completion, got %v", finalSnap.ActiveRemotes)
	}
	if got := atomic.LoadInt64(&maxInFlight); got < driveCount {
		t.Fatalf("expected maxInFlight >= %d, got %d", driveCount, got)
	}
}

func TestValidateOneDriveNextLink_RejectsUntrustedHostAndDowngrade(t *testing.T) {
	const root = "https://graph.microsoft.com/v1.0"
	if got, err := validateOneDriveNextLink(root, "https://graph.microsoft.com/v1.0/me/drive/sharedWithMe?$skiptoken=abc"); err != nil || got == "" {
		t.Fatalf("expected valid same-host https nextLink, got err=%v", err)
	}
	if _, err := validateOneDriveNextLink(root, "https://attacker.example.com/v1.0/steal"); err == nil {
		t.Fatal("expected untrusted host @odata.nextLink to be rejected")
	}
	if _, err := validateOneDriveNextLink(root, "http://graph.microsoft.com/v1.0/me/drive/sharedWithMe"); err == nil {
		t.Fatal("expected HTTPS->HTTP downgrade @odata.nextLink to be rejected")
	}
}

func TestSafeSharedFileName_SanitizesTraversal(t *testing.T) {
	cases := map[string]string{
		"":              "shared_file",
		".":             "shared_file",
		"..":            "shared_file",
		"../../../":     "shared_file",
		"../../foo.pdf": "foo.pdf",
		`a\b\doc.docx`:  "doc.docx",
	}
	for input, want := range cases {
		if got := safeSharedFileName(input); got != want {
			t.Fatalf("safeSharedFileName(%q) = %q, want %q", input, got, want)
		}
	}
}

func TestStartSharedTransfer_RejectsLocalDotDotTraversal(t *testing.T) {
	reqJSON, _ := json.Marshal(SharedTransferRequest{
		Remote:     sharedRemotePrefix + "any_remote",
		RemoteType: "drive",
		ItemID:     "item1",
		ItemName:   "report.pdf",
		DstRemote:  "",
		DstPath:    "/tmp/../etc/evil.pdf",
	})
	resp := StartSharedTransferInternal(string(reqJSON))
	if resp.Success {
		t.Fatalf("expected local dst_path with '..' traversal to be rejected, got success: %+v", resp)
	}
}

func TestStartSharedTransfer_RejectsUnexportableGoogleWorkspaceMime(t *testing.T) {
	InitRcloneInternal("")
	if resp := SetRemoteConfigInternal("gdrive_map_test", "drive", `{"token":"{\"access_token\":\"tok\"}"}`); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}

	exportable := []string{
		"application/vnd.google-apps.document",
		"application/vnd.google-apps.spreadsheet",
		"application/vnd.google-apps.presentation",
		"application/vnd.google-apps.drawing",
		"application/vnd.google-apps.script",
	}
	for _, m := range exportable {
		if !isExportableGoogleNativeDocMime(m) {
			t.Errorf("expected %q to be exportable", m)
		}
	}

	unexportable := []string{
		"application/vnd.google-apps.map",
		"application/vnd.google-apps.form",
		"application/vnd.google-apps.site",
		"application/vnd.google-apps.jam",
	}
	for _, m := range unexportable {
		if isExportableGoogleNativeDocMime(m) {
			t.Errorf("expected %q NOT to be exportable", m)
		}
	}

	reqJSON, _ := json.Marshal(SharedTransferRequest{
		Remote:     sharedRemotePrefix + "gdrive_map_test",
		RemoteType: "drive",
		ItemID:     "map_file_1",
		ItemName:   "Copia di Lofoten Public",
		MimeType:   "application/vnd.google-apps.map",
		DstRemote:  "",
		DstPath:    filepath.Join(t.TempDir(), "map.pdf"),
	})
	resp := StartSharedTransferInternal(string(reqJSON))
	if resp.Success {
		t.Fatalf("expected unexportable google map shared transfer to fail cleanly, got success: %+v", resp)
	}
	if !strings.Contains(strings.ToLower(resp.Error), "cannot be exported") {
		t.Fatalf("expected clear non-exportable error, got: %q", resp.Error)
	}
}

func TestRemoteSupportsSharedWithMe_AllProviders(t *testing.T) {
	mem := newMemoryStorage()
	mem.SetValue("NC", "type", "webdav")
	mem.SetValue("NC", "vendor", "nextcloud")
	mem.SetValue("NC", "url", "https://cloud.example.com/remote.php/dav/files/u/")
	mem.SetValue("GenericDav", "type", "webdav")
	mem.SetValue("GenericDav", "url", "https://dav.example.com/")

	supported := []string{
		"drive", "onedrive", "dropbox",
		"mega", "pcloud", "koofr", "kdrive", "box", "yandex", "seafile", "google photos",
	}
	for _, typ := range supported {
		if !remoteSupportsSharedWithMe(mem, "r_"+typ, typ) {
			t.Errorf("expected %q to support Shared with Me", typ)
		}
	}
	if !remoteSupportsSharedWithMe(mem, "NC", "webdav") {
		t.Errorf("expected Nextcloud to support Shared with Me")
	}
	for _, typ := range []string{"sftp", "ftp", "smb", "s3", "b2", "crypt", "local", "protondrive", "filen"} {
		if remoteSupportsSharedWithMe(mem, "u_"+typ, typ) {
			t.Errorf("expected %q NOT to support Shared with Me", typ)
		}
	}
	if remoteSupportsSharedWithMe(mem, "GenericDav", "webdav") {
		t.Errorf("expected generic WebDAV NOT to support Shared with Me")
	}
}

func TestSharedWithMe_PCloudBoxYandexKDriveSeafile(t *testing.T) {
	cdnSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "" {
			t.Errorf("expected Authorization header to be stripped on cross-host CDN redirect, got %q", r.Header.Get("Authorization"))
		}
		_, _ = w.Write([]byte("hello-shared-stream"))
	}))
	defer cdnSrv.Close()

	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		// pCloud
		case r.URL.Path == "/listshares":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": 0,
				"shares": map[string]any{
					"incoming": []map[string]any{
						{"folderid": 900, "sharename": "Shared Pics", "frommail": "alice@pcloud.test", "canmodify": true},
					},
				},
			})
		case r.URL.Path == "/listfolder":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": 0,
				"metadata": map[string]any{
					"contents": []map[string]any{
						{"fileid": 901, "name": "pic.jpg", "isfolder": false, "size": 19, "contenttype": "image/jpeg"},
					},
				},
			})
		case r.URL.Path == "/getfilelink":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"result": 0,
				"hosts":  []string{strings.TrimPrefix(cdnSrv.URL, "http://")},
				"path":   "/pic.jpg",
			})
		// Box
		case r.URL.Path == "/2.0/users/me":
			_ = json.NewEncoder(w).Encode(map[string]any{"id": "me-1"})
		case r.URL.Path == "/2.0/folders/0/items":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"total_count": 2,
				"entries": []map[string]any{
					{"type": "file", "id": "mine", "name": "Mine.txt", "owned_by": map[string]string{"id": "me-1"}},
					{"type": "file", "id": "theirs", "name": "Shared.pdf", "size": 19, "owned_by": map[string]string{"id": "other-2", "name": "Bob"}},
				},
			})
		case r.URL.Path == "/2.0/files/theirs/content":
			http.Redirect(w, r, cdnSrv.URL+"/box.pdf", http.StatusFound)
		// Yandex
		case r.URL.Path == "/v1/disk/resources":
			if r.Header.Get("Authorization") != "OAuth test-yandex" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"_embedded": map[string]any{
					"items": []map[string]any{
						{"name": "OwnedFolder", "path": "disk:/OwnedFolder", "type": "dir", "share": map[string]any{"is_owned": true, "rights": "rw"}},
						{"name": "TeamFolder", "path": "disk:/TeamFolder", "type": "dir", "share": map[string]any{"is_owned": false, "rights": "r"}},
					},
				},
			})
		// kDrive
		case r.URL.Path == "/3/drive/42/files/shared-with-me":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"data": []map[string]any{
					{"id": 88, "name": "kshared.txt", "type": "file", "size": 19},
				},
			})
		// Seafile
		case r.URL.Path == "/api2/beshared-repos/":
			_ = json.NewEncoder(w).Encode([]map[string]any{
				{"repo_id": "sf-repo-1", "repo_name": "SharedLib", "user": "carol@example.com", "permission": "rw"},
			})
		case r.URL.Path == "/api2/repos/sf-repo-1/dir/":
			_ = json.NewEncoder(w).Encode([]map[string]any{
				{"id": "file-1", "name": "readme.md", "type": "file", "size": 19},
			})
		case r.URL.Path == "/api2/repos/sf-repo-1/file/":
			_, _ = fmt.Fprintf(w, "%q", cdnSrv.URL+"/readme.md")
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevP := pcloudAPIBaseOverride
	pcloudAPIBaseOverride = srv.URL
	defer func() { pcloudAPIBaseOverride = prevP }()
	prevB := boxAPIBaseURL
	boxAPIBaseURL = srv.URL + "/2.0"
	defer func() { boxAPIBaseURL = prevB }()
	prevY := yandexAPIBaseURL
	yandexAPIBaseURL = srv.URL + "/v1/disk"
	defer func() { yandexAPIBaseURL = prevY }()
	prevK := kdriveAPIBaseURL
	kdriveAPIBaseURL = srv.URL
	defer func() { kdriveAPIBaseURL = prevK }()
	prevS := seafileAPIBaseOverride
	seafileAPIBaseOverride = srv.URL
	defer func() { seafileAPIBaseOverride = prevS }()

	initTestMemStorage(t, fmt.Sprintf(`[MyPCloud]
type = pcloud
token = {"access_token":"test-pc","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}

[MyBox]
type = box
token = {"access_token":"test-box","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}

[MyYandex]
type = yandex
token = {"access_token":"test-yandex","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}

[MyKDrive]
type = kdrive
drive_id = 42
endpoint = %s
token = {"access_token":"test-kd","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}

[MySeafile]
type = seafile
url = %s
auth_token = test-sf
`, srv.URL, srv.URL))

	// pCloud root -> subfolder -> stream download
	pcRoot := ListSharedWithMeInternal("MyPCloud", "", "", "")
	if !pcRoot.Success || len(pcRoot.Data.(SharedListResponse).Items) != 1 {
		t.Fatalf("pCloud root shared failed: %+v", pcRoot)
	}
	pcSub := ListSharedWithMeInternal("MyPCloud", "900", "", "Shared Pics")
	if !pcSub.Success || len(pcSub.Data.(SharedListResponse).Items) != 1 || !pcSub.Data.(SharedListResponse).Items[0].CanDownload {
		t.Fatalf("pCloud subfolder shared failed: %+v", pcSub)
	}

	// Box root filters out owned_by.id == me-1 + redirects cleanly without leaking auth
	boxRoot := ListSharedWithMeInternal("MyBox", "", "", "")
	if !boxRoot.Success {
		t.Fatalf("Box root shared failed: %s", boxRoot.Error)
	}
	boxItems := boxRoot.Data.(SharedListResponse).Items
	if len(boxItems) != 1 || boxItems[0].ID != "theirs" || !boxItems[0].CanDownload {
		t.Fatalf("unexpected Box shared items: %+v", boxItems)
	}
	dstFile := filepath.Join(t.TempDir(), "box.pdf")
	boxReq, _ := json.Marshal(SharedTransferRequest{
		Remote:     sharedRemotePrefix + "MyBox",
		RemoteType: "box",
		ItemID:     "theirs",
		ItemName:   "Shared.pdf",
		DstRemote:  "",
		DstPath:    dstFile,
	})
	trResp := StartSharedTransferInternal(string(boxReq))
	if !trResp.Success {
		t.Fatalf("Box shared transfer start failed: %s", trResp.Error)
	}
	job := waitForSharedTransferDone(t, trResp.Data.(*TransferJob).ID)
	if job.Status != "completed" {
		t.Fatalf("Box shared transfer failed: %+v", job)
	}
	got, err := os.ReadFile(dstFile)
	if err != nil || string(got) != "hello-shared-stream" {
		t.Fatalf("Box shared download mismatch: err=%v got=%q", err, string(got))
	}

	// Yandex filters share.is_owned == false
	yxRoot := ListSharedWithMeInternal("MyYandex", "", "", "")
	if !yxRoot.Success {
		t.Fatalf("Yandex root shared failed: %s", yxRoot.Error)
	}
	yxItems := yxRoot.Data.(SharedListResponse).Items
	if len(yxItems) != 1 || yxItems[0].Name != "TeamFolder" || !yxItems[0].IsMounted {
		t.Fatalf("unexpected Yandex shared items: %+v", yxItems)
	}

	// kDrive root
	kdRoot := ListSharedWithMeInternal("MyKDrive", "", "", "")
	if !kdRoot.Success || len(kdRoot.Data.(SharedListResponse).Items) != 1 || !kdRoot.Data.(SharedListResponse).Items[0].CanDownload {
		t.Fatalf("kDrive root shared failed: %+v", kdRoot)
	}

	// Seafile root -> subfolder -> stream download
	sfRoot := ListSharedWithMeInternal("MySeafile", "", "", "")
	if !sfRoot.Success || len(sfRoot.Data.(SharedListResponse).Items) != 1 {
		t.Fatalf("Seafile root shared failed: %+v", sfRoot)
	}
	sfSub := ListSharedWithMeInternal("MySeafile", "", "sf-repo-1", "")
	if !sfSub.Success || len(sfSub.Data.(SharedListResponse).Items) != 1 || !sfSub.Data.(SharedListResponse).Items[0].CanDownload {
		t.Fatalf("Seafile subfolder shared failed: %+v", sfSub)
	}
}

