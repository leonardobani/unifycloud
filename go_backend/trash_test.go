package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func initTestMemStorage(t *testing.T, ini string) {
	t.Helper()
	InitRcloneInternal("")
	resp := LoadConfigInMemoryInternal(ini)
	if !resp.Success {
		t.Fatalf("LoadConfigInMemoryInternal failed: %s", resp.Error)
	}
	t.Cleanup(func() {
		LoadConfigInMemoryInternal("")
	})
}

func TestRemoteSupportsTrashCapabilities(t *testing.T) {
	mem := newMemoryStorage()
	mem.SetValue("MyDrive", "type", "drive")
	mem.SetValue("MyDropbox", "type", "dropbox")
	mem.SetValue("MyOneDrive", "type", "onedrive")
	mem.SetValue("MyNextcloud", "type", "webdav")
	mem.SetValue("MyNextcloud", "vendor", "nextcloud")
	mem.SetValue("MyNextcloud", "url", "https://cloud.example.com/remote.php/dav/files/alice/")
	mem.SetValue("GenericDav", "type", "webdav")
	mem.SetValue("GenericDav", "url", "https://dav.example.com/")
	mem.SetValue("HomeSFTP", "type", "sftp")
	mem.SetValue("Vault", "type", "crypt")

	if !remoteSupportsTrash(mem, "MyDrive", "drive") {
		t.Fatalf("expected Google Drive to support trash")
	}
	if !remoteSupportsTrash(mem, "MyDropbox", "dropbox") {
		t.Fatalf("expected Dropbox to support trash")
	}
	if !remoteSupportsTrash(mem, "MyNextcloud", "webdav") {
		t.Fatalf("expected Nextcloud WebDAV to support trash")
	}
	if !remoteSupportsTrash(mem, "MyOneDrive", "onedrive") {
		t.Fatalf("expected OneDrive to advertise trash support")
	}
	if remoteSupportsTrash(mem, "GenericDav", "webdav") {
		t.Fatalf("expected generic WebDAV not to advertise trash")
	}
	if remoteSupportsTrash(mem, "HomeSFTP", "sftp") {
		t.Fatalf("expected SFTP not to advertise trash")
	}
	if remoteSupportsTrash(mem, "Vault", "crypt") {
		t.Fatalf("expected Crypt vault not to advertise trash")
	}
}

func TestGoogleDriveTrashListRestoreDeleteEmpty(t *testing.T) {
	var (
		restoredID string
		deletedID  string
		emptied    bool
	)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-drive-token" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/drive/v3/files":
			if !strings.Contains(r.URL.Query().Get("q"), "trashed=true") {
				t.Errorf("expected trashed=true query, got %q", r.URL.Query().Get("q"))
			}
			orderBy := r.URL.Query().Get("orderBy")
			if strings.Contains(orderBy, "trashedTime") {
				t.Errorf("Google Drive API v3 rejects trashedTime in orderBy with HTTP 400, got %q", orderBy)
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			if orderBy != "modifiedTime desc,name" {
				t.Errorf("expected orderBy=modifiedTime desc,name, got %q", orderBy)
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"files": []map[string]interface{}{
					{
						"id":                "trash_dir_2",
						"name":              "Archived",
						"mimeType":          "application/vnd.google-apps.folder",
						"trashedTime":       "2026-12-13T08:30:00Z",
						"explicitlyTrashed": true,
					},
					{
						"id":                "trash_child_implicit",
						"name":              "Nested.txt",
						"mimeType":          "text/plain",
						"explicitlyTrashed": false,
					},
					{
						"id":                "trash_file_1",
						"name":              "Old Budget.xlsx",
						"mimeType":          "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
						"size":              "24576",
						"modifiedTime":      "2026-12-10T10:00:00Z",
						"trashedTime":       "2026-12-14T12:00:00Z",
						"explicitlyTrashed": true,
						"capabilities": map[string]bool{
							"canUntrash": true,
							"canDelete":  true,
						},
					},
				},
			})
		case r.Method == http.MethodPatch && r.URL.Path == "/drive/v3/files/trash_file_1":
			var body map[string]interface{}
			_ = json.NewDecoder(r.Body).Decode(&body)
			if body["trashed"] != false {
				t.Errorf("expected trashed=false payload, got %#v", body)
			}
			restoredID = "trash_file_1"
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write([]byte(`{"id":"trash_file_1","trashed":false}`))
		case r.Method == http.MethodDelete && r.URL.Path == "/drive/v3/files/trash_dir_2":
			deletedID = "trash_dir_2"
			w.WriteHeader(http.StatusNoContent)
		case r.Method == http.MethodDelete && r.URL.Path == "/drive/v3/files/trash":
			emptied = true
			w.WriteHeader(http.StatusNoContent)
		default:
			t.Errorf("unexpected Drive request: %s %s", r.Method, r.URL.String())
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	initTestMemStorage(t, `[MyDrive]
type = drive
token = {"access_token":"test-drive-token","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	listResp := ListTrashInternal("MyDrive")
	if !listResp.Success {
		t.Fatalf("ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if !res.SupportsEmptyTrash {
		t.Fatalf("expected Drive to support EmptyTrash")
	}
	if len(res.Items) != 2 {
		t.Fatalf("expected 2 trashed items, got %d", len(res.Items))
	}
	if res.Items[0].ID != "trash_file_1" || res.Items[0].Size != 24576 || !res.Items[0].CanRestore || !res.Items[0].CanDeletePermanently {
		t.Fatalf("unexpected first drive trash item: %+v", res.Items[0])
	}
	if !res.Items[1].IsDir || res.Items[1].Name != "Archived" {
		t.Fatalf("unexpected second drive trash item: %+v", res.Items[1])
	}

	if r := RestoreTrashItemInternal("__uc_trash__:MyDrive", "trash_file_1", ""); !r.Success {
		t.Fatalf("RestoreTrashItemInternal failed: %s", r.Error)
	}
	if restoredID != "trash_file_1" {
		t.Fatalf("expected restore call for trash_file_1, got %q", restoredID)
	}

	if r := DeleteTrashItemInternal("MyDrive", "trash_dir_2"); !r.Success {
		t.Fatalf("DeleteTrashItemInternal failed: %s", r.Error)
	}
	if deletedID != "trash_dir_2" {
		t.Fatalf("expected delete call for trash_dir_2, got %q", deletedID)
	}

	if r := EmptyTrashInternal("MyDrive"); !r.Success {
		t.Fatalf("EmptyTrashInternal failed: %s", r.Error)
	}
	if !emptied {
		t.Fatalf("expected empty trash endpoint to be called")
	}

	// Reject traversal/invalid IDs
	if r := DeleteTrashItemInternal("MyDrive", "../evil"); r.Success {
		t.Fatalf("expected path traversal trash ID to fail")
	}
}

func TestNextcloudTrashbinListRestoreDeleteEmpty(t *testing.T) {
	var (
		movedDest string
		deleted   string
		emptied   bool
	)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == "PROPFIND" && r.URL.Path == "/remote.php/dav/trashbin/alice/trash":
			w.WriteHeader(http.StatusMultiStatus)
			_, _ = w.Write([]byte(`<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">
  <d:response>
    <d:href>/remote.php/dav/trashbin/alice/trash/</d:href>
    <d:propstat>
      <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
  <d:response>
    <d:href>/remote.php/dav/trashbin/alice/trash/notes.md.d1734200000</d:href>
    <d:propstat>
      <d:prop>
        <d:resourcetype/>
        <d:getcontentlength>1024</d:getcontentlength>
        <d:getcontenttype>text/markdown</d:getcontenttype>
        <nc:trashbin-filename>notes.md</nc:trashbin-filename>
        <nc:trashbin-original-location>Work/notes.md</nc:trashbin-original-location>
        <nc:trashbin-deletion-time>1734200000</nc:trashbin-deletion-time>
      </d:prop>
      <d:status>HTTP/1.1 200 OK</d:status>
    </d:propstat>
  </d:response>
</d:multistatus>`))
		case r.Method == "MOVE" && r.URL.Path == "/remote.php/dav/trashbin/alice/trash/notes.md.d1734200000":
			movedDest = r.Header.Get("Destination")
			w.WriteHeader(http.StatusCreated)
		case r.Method == http.MethodDelete && r.URL.Path == "/remote.php/dav/trashbin/alice/trash/notes.md.d1734200000":
			deleted = r.URL.Path
			w.WriteHeader(http.StatusNoContent)
		case r.Method == http.MethodDelete && r.URL.Path == "/remote.php/dav/trashbin/alice/trash":
			emptied = true
			w.WriteHeader(http.StatusNoContent)
		default:
			t.Errorf("unexpected Nextcloud request: %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	initTestMemStorage(t, "[MyNextcloud]\ntype = webdav\nvendor = nextcloud\nuser = alice\npass = secret\nurl = "+srv.URL+"/remote.php/dav/files/alice/\n")

	listResp := ListTrashInternal("MyNextcloud")
	if !listResp.Success {
		t.Fatalf("Nextcloud ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if !res.SupportsEmptyTrash || len(res.Items) != 1 {
		t.Fatalf("unexpected Nextcloud trash response: %+v", res)
	}
	if res.Items[0].Name != "notes.md" || res.Items[0].OriginalPath != "Work/notes.md" || res.Items[0].Size != 1024 {
		t.Fatalf("unexpected Nextcloud trash item: %+v", res.Items[0])
	}

	if r := RestoreTrashItemInternal("MyNextcloud", "notes.md.d1734200000", "Work/notes.md"); !r.Success {
		t.Fatalf("Nextcloud restore failed: %s", r.Error)
	}
	if !strings.HasSuffix(movedDest, "/remote.php/dav/trashbin/alice/restore/notes.md.d1734200000") {
		t.Fatalf("unexpected MOVE destination: %q", movedDest)
	}

	if r := DeleteTrashItemInternal("MyNextcloud", "notes.md.d1734200000"); !r.Success {
		t.Fatalf("Nextcloud delete failed: %s", r.Error)
	}
	if deleted == "" {
		t.Fatalf("expected Nextcloud item DELETE call")
	}

	if r := EmptyTrashInternal("MyNextcloud"); !r.Success {
		t.Fatalf("Nextcloud empty trash failed: %s", r.Error)
	}
	if !emptied {
		t.Fatalf("expected Nextcloud empty trash DELETE call")
	}
}

func TestDropboxTrashListAndRestore(t *testing.T) {
	var restoredRev string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/2/files/list_folder":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"entries": []map[string]interface{}{
					{".tag": "deleted", "name": "draft.txt", "path_lower": "/docs/draft.txt", "path_display": "/Docs/draft.txt"},
					{".tag": "deleted", "name": "recreated.txt", "path_lower": "/recreated.txt", "path_display": "/recreated.txt"},
					{".tag": "file", "name": "recreated.txt", "path_lower": "/recreated.txt", "path_display": "/recreated.txt"},
				},
				"has_more": false,
			})
		case "/2/files/list_revisions":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"entries": []map[string]interface{}{
					{"rev": "rev_abc123"},
				},
			})
		case "/2/files/restore":
			var body map[string]string
			_ = json.NewDecoder(r.Body).Decode(&body)
			restoredRev = body["rev"]
			_ = json.NewEncoder(w).Encode(map[string]interface{}{"name": "draft.txt"})
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevBase := dropboxAPIBaseURL
	dropboxAPIBaseURL = srv.URL
	defer func() { dropboxAPIBaseURL = prevBase }()

	initTestMemStorage(t, `[MyDropbox]
type = dropbox
token = {"access_token":"test-dbx-token","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	listResp := ListTrashInternal("MyDropbox")
	if !listResp.Success {
		t.Fatalf("Dropbox ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if res.SupportsEmptyTrash {
		t.Fatalf("expected Dropbox SupportsEmptyTrash to be false")
	}
	if len(res.Items) != 1 || res.Items[0].Name != "draft.txt" {
		t.Fatalf("expected only still-deleted draft.txt, got %+v", res.Items)
	}
	if !res.Items[0].CanRestore || res.Items[0].CanDeletePermanently {
		t.Fatalf("unexpected Dropbox item capabilities: %+v", res.Items[0])
	}

	if r := RestoreTrashItemInternal("MyDropbox", "/Docs/draft.txt", "Docs/draft.txt"); !r.Success {
		t.Fatalf("Dropbox restore failed: %s", r.Error)
	}
	if restoredRev != "rev_abc123" {
		t.Fatalf("expected restore rev_abc123, got %q", restoredRev)
	}

	if r := EmptyTrashInternal("MyDropbox"); r.Success {
		t.Fatalf("expected Dropbox EmptyTrashInternal to return error")
	}
}

func TestOneDrivePersonalTrash_DeleteCaptureDeltaSyncAndRestore(t *testing.T) {
	var (
		deltaCalls    int
		restoredID    string
		srvURL        string
		returnNotFound bool
	)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-od-personal" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/v1.0/drives/drv_pers/root/delta":
			deltaCalls++
			if r.URL.Query().Get("token") == "latest" {
				_ = json.NewEncoder(w).Encode(map[string]interface{}{
					"value":            []interface{}{},
					"@odata.deltaLink": srvURL + "/v1.0/drives/drv_pers/root/delta?token=delta_2",
				})
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"value": []map[string]interface{}{
					{
						"id":                   "od_web_del_2",
						"name":                 "WebDeleted.docx",
						"size":                 1200,
						"lastModifiedDateTime": "2026-12-20T10:00:00Z",
						"deleted":              map[string]string{"state": "deleted"},
						"parentReference":      map[string]string{"path": "/drives/drv_pers/root:/Work"},
					},
				},
				"@odata.deltaLink": srvURL + "/v1.0/drives/drv_pers/root/delta?token=delta_3",
			})
		case r.Method == http.MethodPost && strings.HasSuffix(r.URL.Path, "/restore"):
			if returnNotFound {
				w.WriteHeader(http.StatusNotFound)
				return
			}
			parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
			restoredID = parts[len(parts)-2]
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write([]byte(`{"id":"` + restoredID + `"}`))
		default:
			t.Errorf("unexpected OneDrive Personal request: %s %s", r.Method, r.URL.String())
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()
	srvURL = srv.URL

	prevGlobal := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = srv.URL
	defer func() { oneDriveGraphBase["global"] = prevGlobal }()

	initTestMemStorage(t, `[MyOneDrive]
type = onedrive
drive_id = drv_pers
drive_type = personal
token = {"access_token":"test-od-personal","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	// Simulate an item deleted directly via UnifyCloud
	recordOneDriveDeletedItem(getMemStorage(), "MyOneDrive", TrashItem{
		ID:           "od_local_del_1",
		Name:         "Invoice.pdf",
		OriginalPath: "Finance/Invoice.pdf",
		Size:         4096,
		TrashedTime:  "2026-12-21T09:00:00Z",
	})

	// 1st ListTrash initializes delta baseline (token=latest) and returns journaled item + web_trash_url
	r1 := ListTrashInternal("MyOneDrive")
	if !r1.Success {
		t.Fatalf("1st OneDrive ListTrashInternal failed: %s", r1.Error)
	}
	res1 := r1.Data.(TrashListResponse)
	if res1.SupportsEmptyTrash {
		t.Fatalf("expected OneDrive Personal SupportsEmptyTrash=false")
	}
	if res1.WebTrashURL != oneDrivePersonalWebTrashURL {
		t.Fatalf("unexpected OneDrive Personal WebTrashURL: %q", res1.WebTrashURL)
	}
	if len(res1.Items) != 1 || res1.Items[0].ID != "od_local_del_1" || !res1.Items[0].CanRestore || res1.Items[0].CanDeletePermanently {
		t.Fatalf("unexpected 1st OneDrive Personal trash items: %+v", res1.Items)
	}

	// 2nd ListTrash polls delta_2 and merges externally deleted WebDeleted.docx
	r2 := ListTrashInternal("MyOneDrive")
	if !r2.Success {
		t.Fatalf("2nd OneDrive ListTrashInternal failed: %s", r2.Error)
	}
	res2 := r2.Data.(TrashListResponse)
	if deltaCalls != 2 || len(res2.Items) != 2 {
		t.Fatalf("expected 2 delta calls and 2 merged items, got calls=%d items=%+v", deltaCalls, res2.Items)
	}
	if res2.Items[1].ID != "od_web_del_2" || res2.Items[1].OriginalPath != "Work/WebDeleted.docx" {
		t.Fatalf("unexpected delta-discovered item: %+v", res2.Items[1])
	}

	// Restore od_local_del_1 -> calls POST /items/od_local_del_1/restore and removes from journal
	if resp := RestoreTrashItemInternal("MyOneDrive", "od_local_del_1", ""); !resp.Success {
		t.Fatalf("OneDrive Personal restore failed: %s", resp.Error)
	}
	if restoredID != "od_local_del_1" {
		t.Fatalf("expected restore for od_local_del_1, got %q", restoredID)
	}
	if rem := loadOneDriveTrashJournal(getMemStorage(), "MyOneDrive"); len(rem) != 1 || rem[0].ID != "od_web_del_2" {
		t.Fatalf("expected od_local_del_1 removed from journal, got %+v", rem)
	}

	// 404 on restore prunes stale entry cleanly
	returnNotFound = true
	if resp := RestoreTrashItemInternal("MyOneDrive", "od_web_del_2", ""); resp.Success {
		t.Fatalf("expected 404 restore to return error")
	}
	if rem := loadOneDriveTrashJournal(getMemStorage(), "MyOneDrive"); len(rem) != 0 {
		t.Fatalf("expected stale 404 entry pruned from journal, got %+v", rem)
	}

	// Permanent delete & empty trash return clear errors on Personal
	if resp := DeleteTrashItemInternal("MyOneDrive", "od_web_del_2"); resp.Success {
		t.Fatalf("expected Personal permanent delete to fail cleanly")
	}
	if resp := EmptyTrashInternal("MyOneDrive"); resp.Success {
		t.Fatalf("expected OneDrive EmptyTrashInternal to fail cleanly")
	}
}

func TestOneDriveBusinessTrash_SharePointSiteRecycleBinAndFallback(t *testing.T) {
	var (
		bizRestoreIDs []string
		bizDeleteIDs  []string
		forbidBeta    bool
	)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/v1.0/drives/drv_biz":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"id":        "drv_biz",
				"driveType": "business",
				"webUrl":    "https://contoso-my.sharepoint.com/personal/alice/Documents",
				"sharepointIds": map[string]string{
					"siteId": "site_uuid_99",
				},
			})
		case r.Method == http.MethodGet && r.URL.Path == "/beta/sites/site_uuid_99/recycleBin/items":
			if forbidBeta {
				w.WriteHeader(http.StatusForbidden)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"value": []map[string]interface{}{
					{
						"id":                  "sp_item_1",
						"name":                "Q4_Plan.pptx",
						"size":                8192,
						"deletedDateTime":     "2026-12-22T11:00:00Z",
						"deletedFromLocation": "Documents/Plans",
						"itemType":            "file",
					},
				},
			})
		case r.Method == http.MethodPost && r.URL.Path == "/beta/sites/site_uuid_99/recycleBin/items/restore":
			var body struct {
				IDs []string `json:"ids"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			bizRestoreIDs = body.IDs
			w.WriteHeader(http.StatusMultiStatus)
		case r.Method == http.MethodPost && r.URL.Path == "/beta/sites/site_uuid_99/recycleBin/items/delete":
			var body struct {
				IDs []string `json:"ids"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			bizDeleteIDs = body.IDs
			w.WriteHeader(http.StatusNoContent)
		case r.Method == http.MethodGet && r.URL.Path == "/v1.0/drives/drv_biz/root/delta":
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"value": []interface{}{},
			})
		default:
			t.Errorf("unexpected Business OneDrive request: %s %s", r.Method, r.URL.String())
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevGlobal := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = srv.URL
	defer func() { oneDriveGraphBase["global"] = prevGlobal }()

	initTestMemStorage(t, `[WorkOneDrive]
type = onedrive
drive_id = drv_biz
drive_type = business
token = {"access_token":"test-od-biz","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	listResp := ListTrashInternal("WorkOneDrive")
	if !listResp.Success {
		t.Fatalf("OneDrive Business ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if len(res.Items) != 1 || res.Items[0].ID != "sp_item_1" || !res.Items[0].CanRestore || !res.Items[0].CanDeletePermanently {
		t.Fatalf("unexpected Business trash response: %+v", res)
	}
	if res.WebTrashURL != "https://contoso-my.sharepoint.com/personal/alice/_layouts/15/AdminRecycleBin.aspx" {
		t.Fatalf("unexpected Business WebTrashURL: %q", res.WebTrashURL)
	}

	if r := RestoreTrashItemInternal("WorkOneDrive", "sp_item_1", ""); !r.Success {
		t.Fatalf("OneDrive Business restore failed: %s", r.Error)
	}
	if len(bizRestoreIDs) != 1 || bizRestoreIDs[0] != "sp_item_1" {
		t.Fatalf("expected Business restore IDs [sp_item_1], got %v", bizRestoreIDs)
	}

	if r := DeleteTrashItemInternal("WorkOneDrive", "sp_item_1"); !r.Success {
		t.Fatalf("OneDrive Business permanent delete failed: %s", r.Error)
	}
	if len(bizDeleteIDs) != 1 || bizDeleteIDs[0] != "sp_item_1" {
		t.Fatalf("expected Business delete IDs [sp_item_1], got %v", bizDeleteIDs)
	}

	// Restricted tenant (403 on beta recycleBin) falls back cleanly without error
	forbidBeta = true
	fallbackResp := ListTrashInternal("WorkOneDrive")
	if !fallbackResp.Success {
		t.Fatalf("expected graceful fallback on 403 beta recycleBin, got: %s", fallbackResp.Error)
	}
}

func TestDriveTrashPageCapPreventsSpinLoop(t *testing.T) {
	pagesRequested := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pagesRequested++
		// Every page returns only implicitly-trashed children with nextPageToken set.
		_ = json.NewEncoder(w).Encode(map[string]interface{}{
			"nextPageToken": fmt.Sprintf("page_%d", pagesRequested+1),
			"files": []map[string]interface{}{
				{
					"id":                fmt.Sprintf("child_%d", pagesRequested),
					"name":              "child.txt",
					"mimeType":          "text/plain",
					"explicitlyTrashed": false,
				},
			},
		})
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	initTestMemStorage(t, `[MyDriveCap]
type = drive
token = {"access_token":"test-token","token_type":"Bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	listResp := ListTrashInternal("MyDriveCap")
	if !listResp.Success {
		t.Fatalf("ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if pagesRequested != 10 {
		t.Fatalf("expected Drive trash page cap of 10, got %d", pagesRequested)
	}
	if res.Warning == "" {
		t.Fatalf("expected truncation warning when Drive trash page cap is hit")
	}
}

func TestDropboxTrashTruncationWarning(t *testing.T) {
	pagesRequested := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pagesRequested++
		_ = json.NewEncoder(w).Encode(map[string]interface{}{
			"entries": []map[string]interface{}{
				{".tag": "file", "name": "active.txt", "path_lower": fmt.Sprintf("/f_%d.txt", pagesRequested)},
			},
			"cursor":   fmt.Sprintf("cur_%d", pagesRequested),
			"has_more": true,
		})
	}))
	defer srv.Close()

	prevBase := dropboxAPIBaseURL
	dropboxAPIBaseURL = srv.URL
	defer func() { dropboxAPIBaseURL = prevBase }()

	initTestMemStorage(t, `[MyDropboxCap]
type = dropbox
token = {"access_token":"test-dbx-token","token_type":"bearer","expiry":"2099-01-01T00:00:00Z"}
`)

	listResp := ListTrashInternal("MyDropboxCap")
	if !listResp.Success {
		t.Fatalf("ListTrashInternal failed: %s", listResp.Error)
	}
	res := listResp.Data.(TrashListResponse)
	if pagesRequested != 8 {
		t.Fatalf("expected Dropbox trash scan cap of 8 pages, got %d", pagesRequested)
	}
	if res.Warning == "" {
		t.Fatalf("expected truncation warning when Dropbox has_more remains true")
	}
}
