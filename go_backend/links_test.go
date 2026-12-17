package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseGoogleDriveLink_AllVariants(t *testing.T) {
	cases := []struct {
		raw        string
		wantID     string
		wantResKey string
		wantOK     bool
	}{
		{"https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQr/view?usp=sharing", "1AbCdEfGhIjKlMnOpQr", "", true},
		{"https://drive.google.com/drive/u/0/folders/0B1234567890abcdef?resourcekey=0-XyZ_987", "0B1234567890abcdef", "0-XyZ_987", true},
		{"https://drive.google.com/drive/mobile/folders/1FolderId98765432", "1FolderId98765432", "", true},
		{"https://drive.google.com/open?id=1OpenParamId12345", "1OpenParamId12345", "", true},
		{"https://drive.google.com/uc?id=1DownloadId12345&export=download", "1DownloadId12345", "", true},
		{"https://docs.google.com/document/d/1GoogleDocId12345/edit", "1GoogleDocId12345", "", true},
		{"https://docs.google.com/spreadsheets/u/2/d/1SheetId12345678/edit#gid=0", "1SheetId12345678", "", true},
		{"https://docs.google.com/presentation/d/1SlideId12345678/edit", "1SlideId12345678", "", true},
		{"https://docs.google.com/document/d/e/2PACX-1vPublishedOnly/pub", "", "", false},
		{"https://example.com/file/d/1AbCdEfGhIjKlMnOpQr/view", "", "", false},
	}

	for _, tc := range cases {
		u, err := url.Parse(tc.raw)
		if err != nil {
			t.Fatalf("url.Parse(%q) failed: %v", tc.raw, err)
		}
		got, ok := parseGoogleDriveLink(u)
		if ok != tc.wantOK {
			t.Errorf("parseGoogleDriveLink(%q) ok=%v, want %v (got=%+v)", tc.raw, ok, tc.wantOK, got)
			continue
		}
		if ok && (got.fileID != tc.wantID || got.resourceKey != tc.wantResKey) {
			t.Errorf("parseGoogleDriveLink(%q) = %+v, want id=%q rk=%q", tc.raw, got, tc.wantID, tc.wantResKey)
		}
	}
}

func TestResolveCloudLink_GoogleDrive_ResourceKeyShortcutAndMultiAccount(t *testing.T) {
	var seenResourceKeyHeader string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		auth := r.Header.Get("Authorization")
		if strings.Contains(r.URL.Path, "/drive/v3/files/1ShortcutId99999") {
			seenResourceKeyHeader = r.Header.Get("X-Goog-Drive-Resource-Keys")
			// Account 1 returns 404, Account 2 returns shortcut pointing to folder!
			if strings.Contains(auth, "token-acct-1") {
				w.WriteHeader(http.StatusNotFound)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"id":          "1ShortcutId99999",
				"name":        "Design Specs",
				"mimeType":    "application/vnd.google-apps.shortcut",
				"webViewLink": "https://drive.google.com/drive/folders/1TargetFolder888",
				"owners":      []map[string]string{{"displayName": "Lead Designer"}},
				"capabilities": map[string]bool{
					"canEdit": true,
				},
				"shortcutDetails": map[string]string{
					"targetId":          "1TargetFolder888",
					"targetMimeType":    "application/vnd.google-apps.folder",
					"targetResourceKey": "0-TargetKey1",
				},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	mem := ensureMemStorageInstalled()
	token1 := `{"access_token":"token-acct-1","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}`
	token2 := `{"access_token":"token-acct-2","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}`
	mem.ReplaceSection("test_link_drive_1", map[string]string{"type": "drive", "token": token1})
	mem.ReplaceSection("test_link_drive_2", map[string]string{"type": "drive", "token": token2})
	defer mem.DeleteSection("test_link_drive_1")
	defer mem.DeleteSection("test_link_drive_2")

	resp := ResolveCloudLinkInternal(
		"https://drive.google.com/file/d/1ShortcutId99999/view?resourcekey=0-InitKey9",
		"",
	)
	if !resp.Success {
		t.Fatalf("ResolveCloudLinkInternal failed: %s", resp.Error)
	}
	res := resp.Data.(ResolveCloudLinkResult)
	if res.Kind != "shared_item" || res.Remote != "test_link_drive_2" || res.Item == nil {
		t.Fatalf("unexpected Drive resolve result: %+v", res)
	}
	if seenResourceKeyHeader != "1ShortcutId99999/0-InitKey9" {
		t.Fatalf("expected X-Goog-Drive-Resource-Keys header, got %q", seenResourceKeyHeader)
	}
	if !res.Item.IsDir || res.Item.ID != "1TargetFolder888" || res.Item.ResourceKey != "0-TargetKey1" || res.Item.RemoteDriveID != "rk:0-TargetKey1" {
		t.Fatalf("unexpected resolved shortcut target: %+v", res.Item)
	}
}

func TestResolveCloudLink_OneDriveAndSharePoint(t *testing.T) {
	rawURL := "https://1drv.ms/x/s!ExampleShareToken123"
	wantShareID := encodeOneDriveShareURL(rawURL)

	var gotPrefer string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.Contains(r.URL.Path, "/shares/"+wantShareID+"/driveItem") {
			gotPrefer = r.Header.Get("Prefer")
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"id":                   "od_item_777",
				"name":                 "Q4_Budget.xlsx",
				"size":                 42000,
				"webUrl":               "https://onedrive.live.com/edit?id=od_item_777",
				"lastModifiedDateTime": "2026-12-01T10:00:00Z",
				"file":                 map[string]string{"mimeType": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"},
				"parentReference":      map[string]string{"driveId": "drv_shared_88"},
				"createdBy": map[string]interface{}{
					"user": map[string]string{"displayName": "Finance Team"},
				},
			})
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()

	prevGlobal := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = srv.URL
	defer func() { oneDriveGraphBase["global"] = prevGlobal }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_link_onedrive", map[string]string{
		"type":   "onedrive",
		"region": "global",
		"token":  validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_link_onedrive")

	resp := ResolveCloudLinkInternal(rawURL, "")
	if !resp.Success {
		t.Fatalf("ResolveCloudLinkInternal OneDrive failed: %s", resp.Error)
	}
	res := resp.Data.(ResolveCloudLinkResult)
	if res.Kind != "shared_item" || res.Provider != "onedrive" || res.Item == nil {
		t.Fatalf("unexpected OneDrive resolve result: %+v", res)
	}
	if gotPrefer != "redeemSharingLinkIfNecessary" {
		t.Fatalf("expected Prefer header, got %q", gotPrefer)
	}
	if res.Item.ID != "od_item_777" || res.Item.RemoteDriveID != "drv_shared_88" || res.Item.Name != "Q4_Budget.xlsx" || res.Item.SharedBy != "Finance Team" {
		t.Fatalf("unexpected OneDrive item: %+v", res.Item)
	}
}

func TestResolveCloudLink_DropboxResolveListAndDirectDownload(t *testing.T) {
	fileLink := "https://www.dropbox.com/scl/fi/abc123/Specs.pdf?rlkey=xyz&dl=0"
	folderLink := "https://www.dropbox.com/scl/fo/folder99/TeamDocs?rlkey=xyz&dl=0"

	apiSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/2/sharing/get_shared_link_metadata":
			var body map[string]string
			_ = json.NewDecoder(r.Body).Decode(&body)
			if body["url"] == folderLink {
				_ = json.NewEncoder(w).Encode(map[string]interface{}{
					".tag": "folder",
					"id":   "id:dbx_folder_99",
					"name": "TeamDocs",
					"url":  folderLink,
				})
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				".tag":            "file",
				"id":              "id:dbx_file_1",
				"name":            "Specs.pdf",
				"url":             fileLink,
				"size":            12,
				"server_modified": "2026-12-01T08:00:00Z",
			})
		case "/2/files/list_folder":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"entries": []map[string]interface{}{
					{
						".tag": "file",
						"id":   "id:child_1",
						"name": "Handbook.pdf",
						"size": 100,
					},
				},
			})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer apiSrv.Close()

	contentSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/2/sharing/get_shared_link_file" && strings.Contains(r.Header.Get("Dropbox-API-Arg"), fileLink) {
			w.Header().Set("Content-Length", "12")
			_, _ = w.Write([]byte("PDF-DBX-BODY"))
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer contentSrv.Close()

	prevAPI := dropboxAPIBaseURL
	prevContent := dropboxContentAPIBaseURL
	dropboxAPIBaseURL = apiSrv.URL
	dropboxContentAPIBaseURL = contentSrv.URL
	defer func() {
		dropboxAPIBaseURL = prevAPI
		dropboxContentAPIBaseURL = prevContent
	}()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_link_dbx", map[string]string{
		"type":  "dropbox",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_link_dbx")

	// 1. Resolve Dropbox file link & stream-download directly via StartSharedTransferInternal!
	fileResp := ResolveCloudLinkInternal(fileLink, "")
	fileRes := fileResp.Data.(ResolveCloudLinkResult)
	if fileRes.Kind != "shared_item" || fileRes.Item == nil || fileRes.Item.IsDir || fileRes.Item.Name != "Specs.pdf" {
		t.Fatalf("unexpected Dropbox file resolve: %+v", fileRes)
	}

	tmpDst := filepath.Join(t.TempDir(), "Specs.pdf")
	reqJSON, _ := json.Marshal(SharedTransferRequest{
		Remote:     "test_link_dbx",
		RemoteType: "dropbox",
		ItemID:     fileRes.Item.ID,
		ItemName:   fileRes.Item.Name,
		WebURL:     fileRes.Item.WebURL,
		IsMounted:  false,
		DstRemote:  "",
		DstPath:    tmpDst,
	})
	xferResp := StartSharedTransferInternal(string(reqJSON))
	if !xferResp.Success {
		t.Fatalf("StartSharedTransferInternal dropbox failed: %s", xferResp.Error)
	}
	job := waitForSharedTransferDone(t, xferResp.Data.(*TransferJob).ID)
	if job.Status != "completed" {
		t.Fatalf("expected completed Dropbox shared download, got %+v", job)
	}
	gotBytes, err := os.ReadFile(tmpDst)
	if err != nil || string(gotBytes) != "PDF-DBX-BODY" {
		t.Fatalf("unexpected downloaded Dropbox content: %q (err=%v)", string(gotBytes), err)
	}

	// 2. Resolve Dropbox shared folder link & list children via ListSharedWithMeInternal!
	folderResp := ResolveCloudLinkInternal(folderLink, "")
	folderRes := folderResp.Data.(ResolveCloudLinkResult)
	if folderRes.Kind != "shared_item" || folderRes.Item == nil || !folderRes.Item.IsDir || folderRes.Item.RemoteDriveID != folderLink {
		t.Fatalf("unexpected Dropbox folder resolve: %+v", folderRes)
	}
	listResp := ListSharedWithMeInternal("test_link_dbx", folderRes.Item.ID, folderRes.Item.RemoteDriveID, "")
	if !listResp.Success {
		t.Fatalf("ListSharedWithMeInternal dropbox shared link folder failed: %s", listResp.Error)
	}
	listData := listResp.Data.(SharedListResponse)
	if len(listData.Items) != 1 || listData.Items[0].Name != "Handbook.pdf" {
		t.Fatalf("unexpected Dropbox shared folder children: %+v", listData.Items)
	}
}

func TestResolveCloudLink_NextcloudHostMatchAndSecurityRejection(t *testing.T) {
	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_link_nc", map[string]string{
		"type":   "webdav",
		"vendor": "nextcloud",
		"url":    "https://cloud.example.org/remote.php/dav/files/alice/",
		"user":   "alice",
	})
	defer mem.DeleteSection("test_link_nc")

	// Matching host resolves cleanly to native_folder!
	okResp := ResolveCloudLinkInternal("https://cloud.example.org/apps/files/?dir=/Photos/2026", "")
	okRes := okResp.Data.(ResolveCloudLinkResult)
	if okRes.Kind != "native_folder" || okRes.Remote != "test_link_nc" || okRes.NativePath != "Photos/2026" {
		t.Fatalf("unexpected Nextcloud resolve result: %+v", okRes)
	}

	// Unrelated host is rejected without contacting or leaking credentials!
	badResp := ResolveCloudLinkInternal("https://evil.example.net/apps/files/?dir=/Photos", "")
	badRes := badResp.Data.(ResolveCloudLinkResult)
	if badRes.Kind != "error" || badRes.ErrorCode != "unsupported_url" {
		t.Fatalf("expected unsupported_url for foreign host, got %+v", badRes)
	}
}

func TestParseGoogleDriveLink_RejectsPublishedToWebUrls(t *testing.T) {
	pubURL, _ := url.Parse("https://docs.google.com/document/d/e/2PACX-1vSomePublishedToken123456/pub")
	if parsed, ok := parseGoogleDriveLink(pubURL); ok {
		t.Fatalf("expected published-to-web Google Docs URL to be rejected, got %+v", parsed)
	}

	normalURL, _ := url.Parse("https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz/edit")
	parsed, ok := parseGoogleDriveLink(normalURL)
	if !ok || parsed.fileID != "1AbCdEfGhIjKlMnOpQrStUvWxYz" {
		t.Fatalf("expected normal Google Docs URL to parse ID, got ok=%v parsed=%+v", ok, parsed)
	}
}
