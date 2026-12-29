package main

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/rclone/rclone/fs/accounting"
	"github.com/rclone/rclone/fs/config/obscure"
	"github.com/rclone/rclone/fs/rc"
)

func TestMemoryStorage_BasicOps(t *testing.T) {
	mem := newMemoryStorage()

	// Initially empty
	if len(mem.GetSectionList()) != 0 {
		t.Errorf("Expected 0 sections, got %d", len(mem.GetSectionList()))
	}
	if mem.HasSection("drive") {
		t.Error("Expected HasSection('drive') to be false")
	}

	// Set values
	mem.SetValue("drive", "type", "drive")
	mem.SetValue("drive", "client_id", "my-client-id")
	mem.SetValue("dropbox", "type", "dropbox")

	if !mem.HasSection("drive") {
		t.Error("Expected HasSection('drive') to be true")
	}
	if len(mem.GetSectionList()) != 2 {
		t.Errorf("Expected 2 sections, got %d", len(mem.GetSectionList()))
	}

	// Get value
	val, ok := mem.GetValue("drive", "client_id")
	if !ok || val != "my-client-id" {
		t.Errorf("Expected 'my-client-id', got %q (ok=%v)", val, ok)
	}

	// Non-existent key
	_, ok = mem.GetValue("drive", "non_existent")
	if ok {
		t.Error("Expected non-existent key to return ok=false")
	}

	// Key list
	keys := mem.GetKeyList("drive")
	if len(keys) != 2 {
		t.Errorf("Expected 2 keys in 'drive', got %d", len(keys))
	}

	// Delete key
	if !mem.DeleteKey("drive", "client_id") {
		t.Error("Expected DeleteKey to return true")
	}
	if mem.DeleteKey("drive", "client_id") {
		t.Error("Expected second DeleteKey to return false")
	}

	// Delete section
	mem.DeleteSection("drive")
	if mem.HasSection("drive") {
		t.Error("Expected HasSection('drive') to be false after DeleteSection")
	}
}

func TestMemoryStorage_SerializeAndLoadIni(t *testing.T) {
	mem := newMemoryStorage()
	mem.SetValue("myremote", "type", "s3")
	mem.SetValue("myremote", "endpoint", "https://s3.example.com")
	mem.SetValue("myremote", "access_key", "ACCESS123")

	serialized, err := mem.Serialize()
	if err != nil {
		t.Fatalf("Serialize failed: %v", err)
	}

	if !strings.Contains(serialized, "[myremote]") {
		t.Error("Expected serialized INI to contain '[myremote]'")
	}
	if !strings.Contains(serialized, "type = s3") {
		t.Error("Expected serialized INI to contain 'type = s3'")
	}

	// Load into a new MemoryStorage
	mem2 := newMemoryStorage()
	iniInput := `
# Comment line
; Another comment
[gdrive]
type = drive
client_id = test-id

[sftp_remote]
type = sftp
host = ssh.example.com
`
	if err := mem2.LoadFromIni(iniInput); err != nil {
		t.Fatalf("LoadFromIni failed: %v", err)
	}

	if !mem2.HasSection("gdrive") || !mem2.HasSection("sftp_remote") {
		t.Error("Expected both sections to be loaded")
	}
	val, ok := mem2.GetValue("sftp_remote", "host")
	if !ok || val != "ssh.example.com" {
		t.Errorf("Expected ssh.example.com, got %q", val)
	}
}

func TestMakeFsTarget(t *testing.T) {
	tests := []struct {
		remote   string
		path     string
		expected string
	}{
		{"", "", "."},
		{"", "folder/sub", "folder/sub"},
		{"", "/absolute/path", "/absolute/path"},
		{"mydrive", "", "mydrive:"},
		{"mydrive", "folder", "mydrive:folder"},
		{"mydrive:", "folder/sub", "mydrive:folder/sub"},
		{"sftp:sub", "file.txt", "sftp:sub/file.txt"},
	}

	for _, tt := range tests {
		got := makeFsTarget(tt.remote, tt.path)
		if got != tt.expected {
			t.Errorf("makeFsTarget(%q, %q) = %q; want %q", tt.remote, tt.path, got, tt.expected)
		}
	}
}

func TestInitRcloneInternal(t *testing.T) {
	// Test memory mode (empty argument)
	resp := InitRcloneInternal("")
	if !resp.Success {
		t.Fatalf("InitRcloneInternal('') failed: %s", resp.Error)
	}
	data, ok := resp.Data.(map[string]string)
	if !ok {
		t.Fatalf("Expected map[string]string data, got %T", resp.Data)
	}
	if data["mode"] != "memory" {
		t.Errorf("Expected mode 'memory', got %v", data["mode"])
	}

	// Test custom file path
	tmpDir := t.TempDir()
	confPath := filepath.Join(tmpDir, "test_rclone.conf")

	resp2 := InitRcloneInternal(confPath)
	if !resp2.Success {
		t.Fatalf("InitRcloneInternal(confPath) failed: %s", resp2.Error)
	}
	data2 := resp2.Data.(map[string]string)
	if data2["mode"] != "file" {
		t.Errorf("Expected mode 'file', got %v", data2["mode"])
	}

	// Reset back to memory mode
	InitRcloneInternal("")
}

func TestConfigManagementInternal(t *testing.T) {
	InitRcloneInternal("")

	// Set remote config
	resp := SetRemoteConfigInternal("test_dropbox", "dropbox", `{"token":"secret_token_123"}`)
	if !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}

	// List remotes
	listResp := ListRemotesInternal()
	if !listResp.Success {
		t.Fatalf("ListRemotesInternal failed: %s", listResp.Error)
	}
	remotes, ok := listResp.Data.([]RemoteInfo)
	if !ok {
		t.Fatalf("Expected slice of RemoteInfo, got %T", listResp.Data)
	}
	found := false
	for _, r := range remotes {
		if r.Name == "test_dropbox" {
			found = true
			break
		}
	}
	if !found {
		t.Error("Expected test_dropbox to be listed in remotes")
	}

	// Export config in memory
	exportResp := ExportConfigInMemoryInternal()
	if !exportResp.Success {
		t.Fatalf("ExportConfigInMemoryInternal failed: %s", exportResp.Error)
	}
	iniStr := exportResp.Data.(string)
	if !strings.Contains(iniStr, "[test_dropbox]") {
		t.Errorf("Exported INI missing [test_dropbox]: %s", iniStr)
	}

	// Delete remote
	delResp := DeleteRemoteInternal("test_dropbox")
	if !delResp.Success {
		t.Fatalf("DeleteRemoteInternal failed: %s", delResp.Error)
	}
}

func TestLocalCRUDOperationsInternal(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	newDir := filepath.Join(tmpDir, "new_folder")

	// 1. MakeDir
	mkResp := MakeDirInternal("", newDir)
	if !mkResp.Success {
		t.Fatalf("MakeDirInternal failed: %s", mkResp.Error)
	}

	// 2. Create a test file
	srcFile := filepath.Join(tmpDir, "sample.txt")
	if err := os.WriteFile(srcFile, []byte("Hello UnifyCloud!"), 0644); err != nil {
		t.Fatalf("Failed to create sample file: %v", err)
	}

	// 3. ListDirectory
	listResp := ListDirectoryInternal("", tmpDir)
	if !listResp.Success {
		t.Fatalf("ListDirectoryInternal failed: %s", listResp.Error)
	}
	items := listResp.Data.([]FileItem)
	if len(items) < 2 {
		t.Errorf("Expected at least 2 items in directory, got %d", len(items))
	}

	// 4. CopyFile
	dstFile := filepath.Join(tmpDir, "new_folder", "copied.txt")
	copyResp := CopyFileInternal("", srcFile, "", dstFile)
	if !copyResp.Success {
		t.Fatalf("CopyFileInternal failed: %s", copyResp.Error)
	}

	if _, err := os.Stat(dstFile); os.IsNotExist(err) {
		t.Errorf("Copied file does not exist at %s", dstFile)
	}

	// 5. DeleteFile
	delResp := DeleteFileInternal("", dstFile)
	if !delResp.Success {
		t.Fatalf("DeleteFileInternal failed: %s", delResp.Error)
	}
}

func TestTransferManagerInternal_Lifecycle(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	srcPath := filepath.Join(tmpDir, "transfer_src.bin")
	dstPath := filepath.Join(tmpDir, "transfer_dst.bin")
	payload := make([]byte, 1024*100) // 100 KB
	if err := os.WriteFile(srcPath, payload, 0644); err != nil {
		t.Fatalf("Failed to create transfer src: %v", err)
	}

	// StartTransfer
	startResp := StartTransferInternal("", srcPath, "", dstPath, false)
	if !startResp.Success {
		t.Fatalf("StartTransferInternal failed: %s", startResp.Error)
	}
	job, ok := startResp.Data.(*TransferJob)
	if !ok || job.ID == "" {
		t.Fatalf("Expected valid job pointer, got %v", startResp.Data)
	}

	// Wait for transfer completion and verify content + stats
	var prog TransferJob
	completed := false
	for i := 0; i < 50; i++ {
		progResp := GetTransferProgressInternal(job.ID)
		if !progResp.Success {
			t.Fatalf("GetTransferProgressInternal failed: %s", progResp.Error)
		}
		pJob, ok := progResp.Data.(*TransferJob)
		if !ok {
			t.Fatalf("Expected *TransferJob, got %T", progResp.Data)
		}
		prog = *pJob
		if prog.Status == "completed" {
			completed = true
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if !completed {
		t.Fatalf("Expected transfer to complete, got status=%q error=%q", prog.Status, prog.Error)
	}
	if prog.Percentage != 100 || prog.TotalBytes != int64(len(payload)) {
		t.Errorf("Expected Percentage=100 and TotalBytes=%d, got %d / %d", len(payload), prog.Percentage, prog.TotalBytes)
	}
	dstBytes, err := os.ReadFile(dstPath)
	if err != nil {
		t.Fatalf("Failed to read destination file: %v", err)
	}
	if len(dstBytes) != len(payload) {
		t.Errorf("Destination size mismatch: want %d, got %d", len(payload), len(dstBytes))
	}

	// Get all transfers
	allResp := GetTransferProgressInternal("")
	if !allResp.Success {
		t.Fatalf("GetAllTransfers failed: %s", allResp.Error)
	}
	allJobs, ok := allResp.Data.([]*TransferJob)
	if !ok || len(allJobs) == 0 {
		t.Fatalf("Expected non-empty []*TransferJob, got %T (%v)", allResp.Data, allResp.Data)
	}

	// Clear completed and verify job was actually removed
	clearResp := ClearCompletedTransfersInternal()
	if !clearResp.Success {
		t.Fatalf("ClearCompletedTransfersInternal failed: %s", clearResp.Error)
	}
	afterClear := GetTransferProgressInternal(job.ID)
	if afterClear.Success {
		t.Errorf("Expected GetTransferProgressInternal(%s) to fail after ClearCompletedTransfersInternal", job.ID)
	}

	// Verify CancelTransferInternal on a non-existent job fails cleanly
	missingCancel := CancelTransferInternal("non_existent_job_id")
	if missingCancel.Success {
		t.Error("Expected CancelTransferInternal on missing job to fail")
	}

	// Verify StartTransferInternal with invalid/missing srcPath fails
	badSrc := StartTransferInternal("", "/", "", dstPath, false)
	if badSrc.Success {
		t.Error("Expected StartTransferInternal with root '/' srcPath to fail")
	}
}

func TestErrorHandlingInternal(t *testing.T) {
	InitRcloneInternal("")

	// SetRemoteConfig with empty args
	resp := SetRemoteConfigInternal("", "", "")
	if resp.Success {
		t.Error("Expected SetRemoteConfigInternal('', '', '') to fail")
	}

	// DeleteRemote with empty arg
	resp = DeleteRemoteInternal("")
	if resp.Success {
		t.Error("Expected DeleteRemoteInternal('') to fail")
	}

	// CancelTransfer with empty arg
	resp = CancelTransferInternal("")
	if resp.Success {
		t.Error("Expected CancelTransferInternal('') to fail")
	}

	// ListDirectory on non-existent remote target
	resp = ListDirectoryInternal("non_existent_remote", "")
	if resp.Success {
		t.Error("Expected ListDirectory on non-existent remote to fail")
	}

	// CopyFile with empty path
	resp = CopyFileInternal("", "", "", "")
	if resp.Success {
		t.Error("Expected CopyFile with empty paths to fail")
	}
}

func TestCreatePublicLinkInternal(t *testing.T) {
	// 1. Empty remote should fail
	resp := CreatePublicLinkInternal("", "file.txt", false)
	if resp.Success {
		t.Error("Expected CreatePublicLink with empty remote to fail")
	}

	// 2. Non-existent remote should fail
	resp = CreatePublicLinkInternal("invalid_fake_remote_123", "file.txt", false)
	if resp.Success {
		t.Error("Expected CreatePublicLink with non-existent remote to fail")
	}

	// 3. Local remote does not support public links
	tmpDir, err := os.MkdirTemp("", "unify_link_test_*")
	if err != nil {
		t.Fatalf("Failed to create temp dir: %v", err)
	}
	defer os.RemoveAll(tmpDir)

	testFile := filepath.Join(tmpDir, "sample.txt")
	_ = os.WriteFile(testFile, []byte("sample"), 0644)

	resp = CreatePublicLinkInternal("local", testFile, false)
	if resp.Success {
		t.Error("Expected CreatePublicLink on local remote to fail as unsupported")
	}
}

func TestStartSyncInternal_LocalToLocal(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	srcDir := filepath.Join(tmpDir, "sync_src")
	dstDir := filepath.Join(tmpDir, "sync_dst")
	_ = os.MkdirAll(srcDir, 0755)
	_ = os.MkdirAll(dstDir, 0755)

	file1 := filepath.Join(srcDir, "doc1.txt")
	file2 := filepath.Join(srcDir, "photo.jpg")
	_ = os.WriteFile(file1, []byte("Content of document 1"), 0644)
	_ = os.WriteFile(file2, []byte("Binary photo data"), 0644)

	// Test 1: StartSyncInternal with "copy" mode (backup)
	copyResp := StartSyncInternal("", srcDir, "", dstDir, "copy")
	if !copyResp.Success {
		t.Fatalf("StartSyncInternal (copy) failed: %s", copyResp.Error)
	}
	job, ok := copyResp.Data.(*TransferJob)
	if !ok || job.ID == "" {
		t.Fatalf("Expected valid sync job, got %v", copyResp.Data)
	}

	dstFile1 := filepath.Join(dstDir, "doc1.txt")
	dstFile2 := filepath.Join(dstDir, "photo.jpg")
	for i := 0; i < 30; i++ {
		time.Sleep(100 * time.Millisecond)
		if _, err := os.Stat(dstFile1); err == nil {
			if _, err2 := os.Stat(dstFile2); err2 == nil {
				break
			}
		}
	}

	if _, err := os.Stat(dstFile1); err != nil {
		t.Errorf("Expected %s to exist after copy sync", dstFile1)
	}
	if _, err := os.Stat(dstFile2); err != nil {
		t.Errorf("Expected %s to exist after copy sync", dstFile2)
	}

	// Test 2: StartSyncInternal with "sync" (mirror) mode
	extraFile := filepath.Join(dstDir, "extra_to_delete.txt")
	_ = os.WriteFile(extraFile, []byte("This should be deleted by mirror sync"), 0644)

	syncResp := StartSyncInternal("", srcDir, "", dstDir, "sync")
	if !syncResp.Success {
		t.Fatalf("StartSyncInternal (sync) failed: %s", syncResp.Error)
	}

	for i := 0; i < 30; i++ {
		time.Sleep(100 * time.Millisecond)
		if _, err := os.Stat(extraFile); os.IsNotExist(err) {
			break
		}
	}

	if _, err := os.Stat(extraFile); !os.IsNotExist(err) {
		t.Errorf("Expected %s to be deleted by mirror sync", extraFile)
	}
}

func TestListDirectoryInternal_Symlinks(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	realSubDir := filepath.Join(tmpDir, "real_dir")
	_ = os.MkdirAll(realSubDir, 0755)
	realFile := filepath.Join(realSubDir, "hello.txt")
	_ = os.WriteFile(realFile, []byte("world"), 0644)

	symlinkDir := filepath.Join(tmpDir, "symlink_dir")
	if err := os.Symlink(realSubDir, symlinkDir); err != nil {
		t.Skipf("Skipping symlink test: symlinks not supported on this platform/filesystem: %v", err)
	}

	symlinkFile := filepath.Join(tmpDir, "symlink_file.txt")
	if err := os.Symlink(realFile, symlinkFile); err != nil {
		t.Skipf("Skipping symlink test: symlinks not supported on this platform/filesystem: %v", err)
	}

	// Test listing tmpDir via local path
	resp := ListDirectoryInternal("", tmpDir)
	if !resp.Success {
		t.Fatalf("ListDirectoryInternal failed: %s", resp.Error)
	}

	items, ok := resp.Data.([]FileItem)
	if !ok {
		t.Fatalf("Expected []FileItem, got %T", resp.Data)
	}

	foundSymlinkDir := false
	foundSymlinkFile := false
	for _, it := range items {
		if it.Name == "symlink_dir" {
			foundSymlinkDir = true
			if !it.IsDir {
				t.Errorf("Expected symlink_dir to be reported as IsDir=true, got false")
			}
		}
		if it.Name == "symlink_file.txt" {
			foundSymlinkFile = true
			if it.IsDir {
				t.Errorf("Expected symlink_file.txt to be reported as IsDir=false, got true")
			}
		}
	}

	if !foundSymlinkDir {
		t.Errorf("symlink_dir was not found in directory listing (was it skipped due to lack of copy_links?)")
	}
	if !foundSymlinkFile {
		t.Errorf("symlink_file.txt was not found in directory listing")
	}
}

func TestListDirectoryInternal_DanglingSymlink(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// Create a valid sibling file alongside a dangling symlink
	validFile := filepath.Join(tmpDir, "valid_sibling.txt")
	if err := os.WriteFile(validFile, []byte("ok"), 0644); err != nil {
		t.Fatalf("Failed to create valid sibling file: %v", err)
	}

	// Create a dangling symlink (pointing to a nonexistent target, like ~/.steampath)
	brokenSymlink := filepath.Join(tmpDir, ".steampath")
	if err := os.Symlink("/nonexistent/target/path", brokenSymlink); err != nil {
		t.Skipf("Skipping symlink test: %v", err)
	}

	resp := ListDirectoryInternal("", tmpDir)
	if !resp.Success {
		t.Fatalf("ListDirectoryInternal failed on directory with dangling symlink: %s", resp.Error)
	}
	items, ok := resp.Data.([]FileItem)
	if !ok {
		t.Fatalf("Expected []FileItem, got %T", resp.Data)
	}
	foundValid := false
	for _, it := range items {
		if it.Name == "valid_sibling.txt" {
			foundValid = true
			if it.IsDir || it.Size != 2 {
				t.Errorf("Unexpected metadata for valid_sibling.txt: %+v", it)
			}
		}
	}
	if !foundValid {
		t.Errorf("Expected valid_sibling.txt to still be listed alongside dangling symlink, got %+v", items)
	}
}

func TestCryptBackend(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// 1. Configure local backend pointing to tmpDir
	respLocal := SetRemoteConfigInternal("test_local", "local", "{}")
	if !respLocal.Success {
		t.Fatalf("Failed to configure test_local: %s", respLocal.Error)
	}

	// 2. Configure crypt backend wrapping test_local:vault
	vaultSubdir := filepath.Join(tmpDir, "vault")
	cryptOpts := map[string]string{
		"remote":                    "test_local:" + vaultSubdir,
		"password":                  "mySuperSecretPassword123",
		"filename_encryption":       "standard",
		"directory_name_encryption": "true",
	}
	optsBytes, _ := json.Marshal(cryptOpts)
	respCrypt := SetRemoteConfigInternal("test_crypt", "crypt", string(optsBytes))
	if !respCrypt.Success {
		t.Fatalf("Failed to configure test_crypt: %s", respCrypt.Error)
	}

	// 3. Verify ListRemotesInternal contains test_crypt with correct remote
	remotesResp := ListRemotesInternal()
	if !remotesResp.Success {
		t.Fatalf("ListRemotesInternal failed: %s", remotesResp.Error)
	}
	remotesList, ok := remotesResp.Data.([]RemoteInfo)
	if !ok {
		t.Fatalf("Expected []RemoteInfo, got %T", remotesResp.Data)
	}
	foundCrypt := false
	for _, r := range remotesList {
		if r.Name == "test_crypt" {
			foundCrypt = true
			if r.Type != "crypt" {
				t.Errorf("Expected type 'crypt', got %q", r.Type)
			}
			if !strings.Contains(r.Remote, "test_local:") {
				t.Errorf("Expected remote to contain 'test_local:', got %q", r.Remote)
			}
		}
	}
	if !foundCrypt {
		t.Fatalf("test_crypt not found in ListRemotes")
	}

	// 4. Create a test file and upload it to test_crypt
	plainContent := "SuperSecretConfidentialData-UnifyCloud-2026"
	srcFile := filepath.Join(tmpDir, "original.txt")
	if err := os.WriteFile(srcFile, []byte(plainContent), 0644); err != nil {
		t.Fatalf("Failed to create src file: %v", err)
	}

	uploadResp := CopyFileInternal("", srcFile, "test_crypt", "secret_report.txt")
	if !uploadResp.Success {
		t.Fatalf("Upload to test_crypt failed: %s", uploadResp.Error)
	}

	// 5. List directory through test_crypt -> should see decrypted "secret_report.txt"
	listResp := ListDirectoryInternal("test_crypt", "")
	if !listResp.Success {
		t.Fatalf("ListDirectory on test_crypt failed: %s", listResp.Error)
	}
	items, ok := listResp.Data.([]FileItem)
	if !ok {
		t.Fatalf("Expected []FileItem, got %T", listResp.Data)
	}
	foundDecrypted := false
	for _, it := range items {
		if it.Name == "secret_report.txt" {
			foundDecrypted = true
			break
		}
	}
	if !foundDecrypted {
		t.Errorf("secret_report.txt not found in test_crypt directory listing")
	}

	// 6. Verify that raw storage in vaultSubdir is encrypted (ciphertext, no plaintext)
	rawEntries, err := os.ReadDir(vaultSubdir)
	if err != nil {
		t.Fatalf("Failed to read raw vault dir: %v", err)
	}
	if len(rawEntries) == 0 {
		t.Fatalf("Expected encrypted file in raw vault dir, found 0 items")
	}
	for _, entry := range rawEntries {
		if entry.Name() == "secret_report.txt" {
			t.Errorf("Filename was NOT encrypted on disk!")
		}
		rawBytes, err := os.ReadFile(filepath.Join(vaultSubdir, entry.Name()))
		if err == nil {
			if strings.Contains(string(rawBytes), plainContent) {
				t.Errorf("Plaintext was found unencrypted inside ciphertext file!")
			}
		}
	}

	// 7. Download file from test_crypt and verify decrypted content matches exactly
	downloadDest := filepath.Join(tmpDir, "downloaded.txt")
	downResp := CopyFileInternal("test_crypt", "secret_report.txt", "", downloadDest)
	if !downResp.Success {
		t.Fatalf("Download from test_crypt failed: %s", downResp.Error)
	}
	readBytes, err := os.ReadFile(downloadDest)
	if err != nil {
		t.Fatalf("Failed to read downloaded file: %v", err)
	}
	if string(readBytes) != plainContent {
		t.Errorf("Downloaded decrypted content mismatch: expected %q, got %q", plainContent, string(readBytes))
	}
}

func TestSecurity_IniInjectionAndPasswordObscure(t *testing.T) {
	InitRcloneInternal("")

	// 1. Reject invalid remote names (INI section injection)
	badNames := []string{
		"bad]name",
		"bad[name",
		"bad\n[evil]\ntype=local",
		"bad:name",
		"bad name",
	}
	for _, name := range badNames {
		resp := SetRemoteConfigInternal(name, "s3", `{}`)
		if resp.Success {
			t.Errorf("Expected SetRemoteConfigInternal to reject remote name %q", name)
		}
	}

	// 2. Reject newline injection in option values
	resp := SetRemoteConfigInternal("valid_s3", "s3", `{"endpoint":"https://example.com\n[injected]\ntype = local"}`)
	if resp.Success {
		t.Error("Expected SetRemoteConfigInternal to reject newline in option value")
	}

	// 3. Obscure password for webdav, sftp, and crypt (password + password2)
	respWebdav := SetRemoteConfigInternal("my_webdav", "webdav", `{"url":"https://cloud.example.com","user":"alice","pass":"SuperPlainPass"}`)
	if !respWebdav.Success {
		t.Fatalf("SetRemoteConfigInternal webdav failed: %s", respWebdav.Error)
	}
	respSftp := SetRemoteConfigInternal("my_sftp", "sftp", `{"host":"sftp.example.com","user":"bob","pass":"SftpPlainPass"}`)
	if !respSftp.Success {
		t.Fatalf("SetRemoteConfigInternal sftp failed: %s", respSftp.Error)
	}
	respCrypt := SetRemoteConfigInternal("my_crypt", "crypt", `{"remote":"my_sftp:/vault","password":"CryptMainPass","password2":"CryptSaltPass"}`)
	if !respCrypt.Success {
		t.Fatalf("SetRemoteConfigInternal crypt failed: %s", respCrypt.Error)
	}
	exported := ExportConfigInMemoryInternal()
	if !exported.Success {
		t.Fatalf("ExportConfigInMemoryInternal failed: %s", exported.Error)
	}
	iniText := exported.Data.(string)
	for _, plain := range []string{"SuperPlainPass", "SftpPlainPass", "CryptMainPass", "CryptSaltPass"} {
		if strings.Contains(iniText, plain) {
			t.Errorf("Expected %q to be obscured in exported INI, found plaintext", plain)
		}
	}

	// Verify already-obscured value is NOT double-obscured
	obscuredWebdavPass, ok := currentMemStorage.GetValue("my_webdav", "pass")
	if !ok || obscuredWebdavPass == "" {
		t.Fatalf("Expected obscured pass in memory storage")
	}
	respWebdav2 := SetRemoteConfigInternal("my_webdav2", "webdav", `{"url":"https://cloud.example.com","user":"alice","pass":"`+obscuredWebdavPass+`"}`)
	if !respWebdav2.Success {
		t.Fatalf("SetRemoteConfigInternal webdav2 failed: %s", respWebdav2.Error)
	}
	obscuredWebdav2Pass, _ := currentMemStorage.GetValue("my_webdav2", "pass")
	if obscuredWebdav2Pass != obscuredWebdavPass {
		t.Errorf("Expected already-obscured password to be preserved, got %q != %q", obscuredWebdav2Pass, obscuredWebdavPass)
	}

	// 4. Reject invalid JSON and invalid option keys
	if badJson := SetRemoteConfigInternal("valid_s3", "s3", `{not-valid-json`); badJson.Success {
		t.Error("Expected SetRemoteConfigInternal to reject invalid JSON")
	}
	if badKey := SetRemoteConfigInternal("valid_s3", "s3", `{"bad=key":"value"}`); badKey.Success {
		t.Error("Expected SetRemoteConfigInternal to reject option key containing '='")
	}
}

func waitForSearchCompletion(t *testing.T, jobID string) SearchJobSnapshot {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		resp := GetSearchStatusInternal(jobID)
		if !resp.Success {
			t.Fatalf("GetSearchStatusInternal(%s) failed: %s", jobID, resp.Error)
		}
		snap, ok := resp.Data.(SearchJobSnapshot)
		if !ok {
			t.Fatalf("Expected SearchJobSnapshot, got %T", resp.Data)
		}
		if snap.Status != "running" {
			return snap
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("Search job %s timed out waiting for completion", jobID)
	return SearchJobSnapshot{}
}

func TestGlobalSearchInternal_FiltersAndDepth(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// Create directory tree:
	// root:
	//   top_report.pdf (200 bytes)
	//   notes.txt (10 bytes)
	//   level1/
	//     sub_report.PDF (500 bytes)
	//     photo.png (300 bytes)
	//     level2/
	//       deep_report.pdf (1000 bytes)
	//       level3/
	//         abyss_report.pdf (50 bytes)
	_ = os.MkdirAll(filepath.Join(tmpDir, "level1", "level2", "level3"), 0755)
	_ = os.WriteFile(filepath.Join(tmpDir, "top_report.pdf"), make([]byte, 200), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "notes.txt"), make([]byte, 10), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "level1", "sub_report.PDF"), make([]byte, 500), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "level1", "photo.png"), make([]byte, 300), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "level1", "level2", "deep_report.pdf"), make([]byte, 1000), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "level1", "level2", "level3", "abyss_report.pdf"), make([]byte, 50), 0644)

	rootOpts, _ := json.Marshal(map[string]string{"root": tmpDir})
	if resp := SetRemoteConfigInternal("search_local", "local", string(rootOpts)); !resp.Success {
		t.Fatalf("Failed to configure search_local: %s", resp.Error)
	}
	defer DeleteRemoteInternal("search_local")

	// 1. Substring query + recursive match across all depths
	req1, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "REPORT",
		"include_dirs": false,
	})
	start1 := StartSearchInternal(string(req1))
	if !start1.Success {
		t.Fatalf("StartSearchInternal failed: %s", start1.Error)
	}
	startData1 := start1.Data.(SearchStartResponse)
	snap1 := waitForSearchCompletion(t, startData1.JobID)
	if snap1.Status != "completed" {
		t.Fatalf("Expected completed, got %s (err=%s)", snap1.Status, snap1.Error)
	}
	if len(snap1.Results) != 4 {
		t.Fatalf("Expected 4 report files, got %d: %+v", len(snap1.Results), snap1.Results)
	}
	for _, it := range snap1.Results {
		if it.Remote != "search_local" {
			t.Errorf("Expected Remote 'search_local', got %q", it.Remote)
		}
	}
	_ = ClearSearchInternal(startData1.JobID)

	// 2. Glob query + extensions + min_size + max_size
	req2, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "*report*",
		"extensions":   []string{".pdf"},
		"min_size":     200,
		"max_size":     600,
		"include_dirs": false,
	})
	start2 := StartSearchInternal(string(req2))
	if !start2.Success {
		t.Fatalf("StartSearchInternal 2 failed: %s", start2.Error)
	}
	snap2 := waitForSearchCompletion(t, start2.Data.(SearchStartResponse).JobID)
	if len(snap2.Results) != 2 {
		t.Fatalf("Expected 2 matching PDFs in [200, 600], got %d: %+v", len(snap2.Results), snap2.Results)
	}
	_ = ClearSearchInternal(snap2.JobID)

	// 3. max_depth = 1 (0 slashes or 1 slash in item.Path)
	req3, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "report",
		"max_depth":    1,
		"include_dirs": false,
	})
	start3 := StartSearchInternal(string(req3))
	if !start3.Success {
		t.Fatalf("StartSearchInternal 3 failed: %s", start3.Error)
	}
	snap3 := waitForSearchCompletion(t, start3.Data.(SearchStartResponse).JobID)
	if len(snap3.Results) != 2 {
		t.Fatalf("Expected 2 results with max_depth=1 (top_report.pdf and level1/sub_report.PDF), got %d: %+v", len(snap3.Results), snap3.Results)
	}
	_ = ClearSearchInternal(snap3.JobID)

	// 4. include_dirs = true
	req4, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "level2",
		"include_dirs": true,
	})
	start4 := StartSearchInternal(string(req4))
	if !start4.Success {
		t.Fatalf("StartSearchInternal 4 failed: %s", start4.Error)
	}
	snap4 := waitForSearchCompletion(t, start4.Data.(SearchStartResponse).JobID)
	foundDir := false
	for _, it := range snap4.Results {
		if it.IsDir && it.Name == "level2" {
			foundDir = true
		}
	}
	if !foundDir {
		t.Errorf("Expected level2 dir in results when include_dirs=true, got %+v", snap4.Results)
	}
	_ = ClearSearchInternal(snap4.JobID)

	// 5. Files inside a folder matching the keyword must NOT match unless their own name matches
	_ = os.MkdirAll(filepath.Join(tmpDir, "budget_folder"), 0755)
	_ = os.WriteFile(filepath.Join(tmpDir, "budget_folder", "unrelated.txt"), []byte("nope"), 0644)
	_ = os.WriteFile(filepath.Join(tmpDir, "budget_folder", "budget_2026.txt"), []byte("yes"), 0644)

	req5, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "budget",
		"include_dirs": false,
	})
	start5 := StartSearchInternal(string(req5))
	if !start5.Success {
		t.Fatalf("StartSearchInternal 5 failed: %s", start5.Error)
	}
	snap5 := waitForSearchCompletion(t, start5.Data.(SearchStartResponse).JobID)
	if len(snap5.Results) != 1 || snap5.Results[0].Name != "budget_2026.txt" {
		t.Fatalf("Expected only budget_2026.txt (not budget_folder/unrelated.txt), got %+v", snap5.Results)
	}
	_ = ClearSearchInternal(snap5.JobID)

	// Explicit path query containing '/' should still match full path
	req6, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"search_local"},
		"query":        "budget_folder/unrel",
		"include_dirs": false,
	})
	start6 := StartSearchInternal(string(req6))
	if !start6.Success {
		t.Fatalf("StartSearchInternal 6 failed: %s", start6.Error)
	}
	snap6 := waitForSearchCompletion(t, start6.Data.(SearchStartResponse).JobID)
	if len(snap6.Results) != 1 || snap6.Results[0].Name != "unrelated.txt" {
		t.Fatalf("Expected path query 'budget_folder/unrel' to match unrelated.txt, got %+v", snap6.Results)
	}
	_ = ClearSearchInternal(snap6.JobID)
}

func TestGlobalSearchInternal_TruncationMultiRemoteAndCrypt(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	dirA := filepath.Join(tmpDir, "cloudA")
	dirB := filepath.Join(tmpDir, "cloudB")
	_ = os.MkdirAll(dirA, 0755)
	_ = os.MkdirAll(dirB, 0755)

	for i := 0; i < 6; i++ {
		_ = os.WriteFile(filepath.Join(dirA, "match_"+string(rune('a'+i))+".txt"), []byte("data"), 0644)
	}
	_ = os.WriteFile(filepath.Join(dirB, "match_b1.txt"), []byte("data"), 0644)

	optsA, _ := json.Marshal(map[string]string{"root": dirA})
	optsB, _ := json.Marshal(map[string]string{"root": dirB})
	SetRemoteConfigInternal("cloud_a", "local", string(optsA))
	SetRemoteConfigInternal("cloud_b", "local", string(optsB))
	defer DeleteRemoteInternal("cloud_a")
	defer DeleteRemoteInternal("cloud_b")

	// 1. MaxResults truncation across remotes
	reqTrunc, _ := json.Marshal(map[string]interface{}{
		"remotes":     []string{"cloud_a", "cloud_b"},
		"query":       "match_",
		"max_results": 3,
	})
	startTrunc := StartSearchInternal(string(reqTrunc))
	if !startTrunc.Success {
		t.Fatalf("StartSearchInternal trunc failed: %s", startTrunc.Error)
	}
	snapTrunc := waitForSearchCompletion(t, startTrunc.Data.(SearchStartResponse).JobID)
	if snapTrunc.Status != "completed" {
		t.Fatalf("Expected completed on truncation, got %s (err=%s)", snapTrunc.Status, snapTrunc.Error)
	}
	if !snapTrunc.Truncated {
		t.Errorf("Expected Truncated=true when max_results=3 and 7 files exist")
	}
	if len(snapTrunc.Results) != 3 {
		t.Errorf("Expected exactly 3 results, got %d", len(snapTrunc.Results))
	}
	_ = ClearSearchInternal(snapTrunc.JobID)

	// 2. Partial failure: one valid remote + one invalid remote -> completed with warning
	reqWarn, _ := json.Marshal(map[string]interface{}{
		"remotes": []string{"cloud_b", "non_existent_cloud_xyz"},
		"query":   "match_b1",
	})
	startWarn := StartSearchInternal(string(reqWarn))
	snapWarn := waitForSearchCompletion(t, startWarn.Data.(SearchStartResponse).JobID)
	if snapWarn.Status != "completed" {
		t.Fatalf("Expected completed when 1 of 2 remotes succeeds, got %s", snapWarn.Status)
	}
	if len(snapWarn.Results) != 1 || snapWarn.Results[0].Remote != "cloud_b" {
		t.Errorf("Expected 1 result from cloud_b, got %+v", snapWarn.Results)
	}
	if len(snapWarn.Warnings) == 0 {
		t.Errorf("Expected non-fatal warning for non_existent_cloud_xyz")
	}
	_ = ClearSearchInternal(snapWarn.JobID)

	// 3. Crypt remote transparent filename decryption during search
	vaultDir := filepath.Join(tmpDir, "vault")
	_ = os.MkdirAll(vaultDir, 0755)
	optsRoot, _ := json.Marshal(map[string]string{"root": tmpDir})
	SetRemoteConfigInternal("root_local", "local", string(optsRoot))
	defer DeleteRemoteInternal("root_local")
	cryptOpts, _ := json.Marshal(map[string]string{
		"remote":                    "root_local:" + vaultDir,
		"password":                  "secretPass123",
		"filename_encryption":       "standard",
		"directory_name_encryption": "true",
	})
	SetRemoteConfigInternal("vault_crypt", "crypt", string(cryptOpts))
	defer DeleteRemoteInternal("vault_crypt")

	plainSrc := filepath.Join(tmpDir, "plain_src.txt")
	_ = os.WriteFile(plainSrc, []byte("secret content"), 0644)
	if up := CopyFileInternal("", plainSrc, "vault_crypt", "nested/classified_budget.pdf"); !up.Success {
		t.Fatalf("Upload to vault_crypt failed: %s", up.Error)
	}

	reqCrypt, _ := json.Marshal(map[string]interface{}{
		"remotes": []string{"vault_crypt"},
		"query":   "classified_budget",
	})
	startCrypt := StartSearchInternal(string(reqCrypt))
	snapCrypt := waitForSearchCompletion(t, startCrypt.Data.(SearchStartResponse).JobID)
	if snapCrypt.Status != "completed" {
		t.Fatalf("Crypt search failed: %s (%s)", snapCrypt.Status, snapCrypt.Error)
	}
	if len(snapCrypt.Results) != 1 || snapCrypt.Results[0].Name != "classified_budget.pdf" {
		t.Fatalf("Expected decrypted classified_budget.pdf, got %+v", snapCrypt.Results)
	}
	_ = ClearSearchInternal(snapCrypt.JobID)
}

func TestGlobalSearchInternal_CancelAndClear(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// Create many nested files so cancellation can run cleanly
	for d := 0; d < 10; d++ {
		sub := filepath.Join(tmpDir, "dir_"+string(rune('0'+d)))
		_ = os.MkdirAll(sub, 0755)
		for f := 0; f < 20; f++ {
			_ = os.WriteFile(filepath.Join(sub, "f_"+string(rune('a'+f))+".dat"), []byte("x"), 0644)
		}
	}

	opts, _ := json.Marshal(map[string]string{"root": tmpDir})
	SetRemoteConfigInternal("cancel_local", "local", string(opts))
	defer DeleteRemoteInternal("cancel_local")

	req, _ := json.Marshal(map[string]interface{}{
		"remotes": []string{"cancel_local"},
		"query":   "f_",
	})
	startResp := StartSearchInternal(string(req))
	if !startResp.Success {
		t.Fatalf("StartSearchInternal failed: %s", startResp.Error)
	}
	jobID := startResp.Data.(SearchStartResponse).JobID

	cancelResp := CancelSearchInternal(jobID)
	if !cancelResp.Success {
		t.Fatalf("CancelSearchInternal failed: %s", cancelResp.Error)
	}

	snap := waitForSearchCompletion(t, jobID)
	if snap.Status != "cancelled" && snap.Status != "completed" {
		t.Errorf("Expected cancelled or completed status, got %s", snap.Status)
	}

	clearResp := ClearSearchInternal(jobID)
	if !clearResp.Success {
		t.Fatalf("ClearSearchInternal failed: %s", clearResp.Error)
	}

	afterClear := GetSearchStatusInternal(jobID)
	if afterClear.Success {
		t.Errorf("Expected GetSearchStatusInternal after ClearSearch to fail")
	}
}

func TestGetRemoteAboutAndMakeFsTargetInternal(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	opts, _ := json.Marshal(map[string]string{"root": tmpDir})
	if resp := SetRemoteConfigInternal("local_about", "local", string(opts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("local_about")

	// Valid local quota
	aboutResp := GetRemoteAboutInternal("local_about")
	if !aboutResp.Success {
		t.Fatalf("GetRemoteAboutInternal failed: %s", aboutResp.Error)
	}
	info, ok := aboutResp.Data.(AboutInfo)
	if !ok {
		t.Fatalf("Expected AboutInfo, got %T", aboutResp.Data)
	}
	if info.Total <= 0 || info.Free < 0 {
		t.Errorf("Expected positive disk quota for local remote, got %+v", info)
	}

	// Non-existent remote
	badAbout := GetRemoteAboutInternal("missing_remote_xyz")
	if badAbout.Success {
		t.Error("Expected GetRemoteAboutInternal on non-existent remote to fail")
	}

	// makeFsTarget with custom local root and absolute paths
	if got := makeFsTarget("local_about", ""); got != "local_about:"+tmpDir {
		t.Errorf("makeFsTarget custom root empty = %q; want %q", got, "local_about:"+tmpDir)
	}
	if got := makeFsTarget("local_about", "sub/dir"); got != "local_about:"+strings.TrimSuffix(tmpDir, "/")+"/sub/dir" {
		t.Errorf("makeFsTarget custom root sub = %q", got)
	}
	// Hardened behavior: explicit root on non-Android MUST contain /storage paths inside tmpDir.
	wantContained := "local_about:" + strings.TrimSuffix(tmpDir, "/") + "/storage/emulated/0/DCIM"
	if got := makeFsTarget("local_about", "/storage/emulated/0/DCIM"); got != wantContained {
		t.Errorf("makeFsTarget /storage prefix = %q; want %q", got, wantContained)
	}
}

func TestDeleteDirPurgeAndMoveTransferInternal(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// 1. DeleteFileInternal purges non-empty directories via fs.ErrorIsDir branch
	dirToDelete := filepath.Join(tmpDir, "purge_me")
	_ = os.MkdirAll(filepath.Join(dirToDelete, "nested"), 0755)
	_ = os.WriteFile(filepath.Join(dirToDelete, "nested", "inner.txt"), []byte("bye"), 0644)

	delDirResp := DeleteFileInternal("", dirToDelete)
	if !delDirResp.Success {
		t.Fatalf("DeleteFileInternal directory purge failed: %s", delDirResp.Error)
	}
	if _, err := os.Stat(dirToDelete); !os.IsNotExist(err) {
		t.Errorf("Expected purged directory %s to be deleted", dirToDelete)
	}

	// 2. DeleteFileInternal on missing file fails
	if missingDel := DeleteFileInternal("", filepath.Join(tmpDir, "does_not_exist.txt")); missingDel.Success {
		t.Error("Expected DeleteFileInternal on missing file to fail")
	}

	// 3. StartTransferInternal with isMove=true removes source and writes destination
	srcMove := filepath.Join(tmpDir, "move_src.txt")
	dstDir := filepath.Join(tmpDir, "move_dst_dir")
	_ = os.MkdirAll(dstDir, 0755)
	_ = os.WriteFile(srcMove, []byte("move-payload"), 0644)

	moveResp := StartTransferInternal("", srcMove, "", dstDir, true)
	if !moveResp.Success {
		t.Fatalf("StartTransferInternal (isMove=true) failed: %s", moveResp.Error)
	}
	moveJob := moveResp.Data.(*TransferJob)
	if !moveJob.IsMove {
		t.Errorf("Expected IsMove=true on returned job snapshot")
	}
	movedDst := filepath.Join(dstDir, "move_src.txt")
	var finalJob TransferJob
	for i := 0; i < 50; i++ {
		p := GetTransferProgressInternal(moveJob.ID)
		finalJob = *(p.Data.(*TransferJob))
		if finalJob.Status == "completed" || finalJob.Status == "failed" {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if finalJob.Status != "completed" {
		t.Fatalf("Expected move transfer to complete, got %s (%s)", finalJob.Status, finalJob.Error)
	}
	if _, err := os.Stat(srcMove); !os.IsNotExist(err) {
		t.Errorf("Expected source %s to be removed after move", srcMove)
	}
	gotMoved, err := os.ReadFile(movedDst)
	if err != nil || string(gotMoved) != "move-payload" {
		t.Errorf("Expected moved file %s with 'move-payload', got %q (err=%v)", movedDst, string(gotMoved), err)
	}
	_ = ClearCompletedTransfersInternal()

	// 4. StartTransferInternal with invalid remote fails asynchronously with Status=failed
	failResp := StartTransferInternal("no_such_remote_src", "file.txt", "", filepath.Join(tmpDir, "out.txt"), false)
	if !failResp.Success {
		t.Fatalf("StartTransferInternal should return queued job even for bad remote, got %s", failResp.Error)
	}
	failID := failResp.Data.(*TransferJob).ID
	for i := 0; i < 50; i++ {
		p := GetTransferProgressInternal(failID)
		j := p.Data.(*TransferJob)
		if j.Status == "failed" {
			if !strings.Contains(j.Error, "failed to open source") {
				t.Errorf("Expected 'failed to open source' error, got %q", j.Error)
			}
			break
		}
		if i == 49 {
			t.Fatalf("Expected job to transition to failed, got %s", j.Status)
		}
		time.Sleep(20 * time.Millisecond)
	}
	_ = ClearCompletedTransfersInternal()
}

func TestMemoryStorage_ValidationAndGlobalSearchEdgeCases(t *testing.T) {
	InitRcloneInternal("")

	// 1. MemoryStorage.Serialize rejects invalid INI characters
	badMem := newMemoryStorage()
	badMem.SetValue("bad]sec", "k", "v")
	if _, err := badMem.Serialize(); err == nil {
		t.Error("Expected Serialize to reject section containing ']'")
	}

	// 2. LoadFromIni skips invalid sections and does NOT auto-inject copy_links=true for local remotes
	mem := newMemoryStorage()
	err := mem.LoadFromIni(`
[invalid section]
key = val

[my_local]
type = local
`)
	if err != nil {
		t.Fatalf("LoadFromIni failed: %v", err)
	}
	if mem.HasSection("invalid section") {
		t.Error("Expected invalid section name with space to be ignored by LoadFromIni")
	}
	if val, ok := mem.GetValue("my_local", "copy_links"); ok {
		t.Errorf("Expected LoadFromIni NOT to auto-inject copy_links for local remote, got %q", val)
	}

	// 3. Global search validation and edge cases
	if badJson := StartSearchInternal("{bad json"); badJson.Success {
		t.Error("Expected StartSearchInternal to fail on invalid JSON")
	}
	if badAfter := StartSearchInternal(`{"modified_after":"not-a-date"}`); badAfter.Success {
		t.Error("Expected StartSearchInternal to fail on invalid modified_after")
	}
	if badBefore := StartSearchInternal(`{"modified_before":"not-a-date"}`); badBefore.Success {
		t.Error("Expected StartSearchInternal to fail on invalid modified_before")
	}
	if emptyGet := GetSearchStatusInternal(""); emptyGet.Success {
		t.Error("Expected GetSearchStatusInternal('') to fail")
	}
	if emptyCancel := CancelSearchInternal(""); emptyCancel.Success {
		t.Error("Expected CancelSearchInternal('') to fail")
	}
	if emptyClear := ClearSearchInternal(""); emptyClear.Success {
		t.Error("Expected ClearSearchInternal('') to fail")
	}

	// 4. Global search: date range + all-targets-failing => status=failed
	tmpDir := t.TempDir()
	oldFile := filepath.Join(tmpDir, "old.txt")
	newFile := filepath.Join(tmpDir, "new.txt")
	_ = os.WriteFile(oldFile, []byte("old"), 0644)
	_ = os.WriteFile(newFile, []byte("new"), 0644)
	oldTime := time.Now().Add(-72 * time.Hour)
	_ = os.Chtimes(oldFile, oldTime, oldTime)

	opts, _ := json.Marshal(map[string]string{"root": tmpDir})
	SetRemoteConfigInternal("date_local", "local", string(opts))
	defer DeleteRemoteInternal("date_local")

	afterTs := time.Now().Add(-24 * time.Hour).UTC().Format(time.RFC3339)
	reqDate, _ := json.Marshal(map[string]interface{}{
		"remotes":        []string{"date_local"},
		"modified_after": afterTs,
		"include_dirs":   false,
	})
	startDate := StartSearchInternal(string(reqDate))
	if !startDate.Success {
		t.Fatalf("StartSearchInternal date filter failed: %s", startDate.Error)
	}
	snapDate := waitForSearchCompletion(t, startDate.Data.(SearchStartResponse).JobID)
	if len(snapDate.Results) != 1 || snapDate.Results[0].Name != "new.txt" {
		t.Errorf("Expected only new.txt after date filter, got %+v", snapDate.Results)
	}
	_ = ClearSearchInternal(snapDate.JobID)

	// All targets failing => status == "failed"
	reqAllFail, _ := json.Marshal(map[string]interface{}{
		"remotes": []string{"definitely_missing_remote_1", "definitely_missing_remote_2"},
		"query":   "anything",
	})
	startFail := StartSearchInternal(string(reqAllFail))
	snapFail := waitForSearchCompletion(t, startFail.Data.(SearchStartResponse).JobID)
	if snapFail.Status != "failed" || snapFail.Error == "" || len(snapFail.Warnings) != 2 {
		t.Errorf("Expected status='failed' with 2 warnings when all remotes fail, got %+v", snapFail)
	}
	_ = ClearSearchInternal(snapFail.JobID)
}

func TestStartSyncInternal_ReliabilityAndStatsIsolation(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// 1. Validation: empty srcPath or missing dir or file instead of dir must fail synchronously
	if emptyResp := StartSyncInternal("", "", "", tmpDir, "copy"); emptyResp.Success {
		t.Error("Expected StartSyncInternal with empty srcPath to fail")
	}
	missingDir := filepath.Join(tmpDir, "missing_dir")
	if missResp := StartSyncInternal("", missingDir, "", tmpDir, "copy"); missResp.Success {
		t.Error("Expected StartSyncInternal with missing local dir to fail")
	}
	notADir := filepath.Join(tmpDir, "file.txt")
	_ = os.WriteFile(notADir, []byte("not a dir"), 0644)
	if fileResp := StartSyncInternal("", notADir, "", tmpDir, "copy"); fileResp.Success {
		t.Error("Expected StartSyncInternal with file srcPath to fail")
	}

	// 2. StatsGroup float64 ETA & counters parsing
	statsGroupID := "sync_stats_test"
	sInfo := accounting.StatsGroup(context.Background(), statsGroupID)
	sInfo.SetTransferQueue(2, 1000)
	tr := sInfo.NewTransferRemoteSize("test.bin", 500, nil, nil)
	sInfo.DoneTransferring("test.bin", true)
	tr.Done(context.Background(), nil)

	jobSnapshot := &TransferJob{
		ID:     statsGroupID,
		Status: "running",
	}
	applyStatsToJobLocked(jobSnapshot, sInfo)
	if jobSnapshot.TotalFiles < 1 || jobSnapshot.FilesTransferred != 1 {
		t.Errorf("Expected FilesTransferred=1 and TotalFiles>=1, got %d / %d", jobSnapshot.FilesTransferred, jobSnapshot.TotalFiles)
	}
	sInfo.ResetCounters()

	// 3. Unreadable source directory inside tree must mark sync as failed (stats.Errored detection)
	if runtime.GOOS != "windows" && os.Geteuid() != 0 {
		permSrc := filepath.Join(tmpDir, "perm_src")
		permSub := filepath.Join(permSrc, "locked_dir")
		permDst := filepath.Join(tmpDir, "perm_dst")
		_ = os.MkdirAll(permSub, 0755)
		_ = os.MkdirAll(permDst, 0755)
		_ = os.WriteFile(filepath.Join(permSrc, "ok.txt"), []byte("ok"), 0644)
		_ = os.WriteFile(filepath.Join(permSub, "secret.txt"), []byte("secret"), 0644)
		if err := os.Chmod(permSub, 0000); err == nil {
			t.Cleanup(func() { _ = os.Chmod(permSub, 0755) })
			permResp := StartSyncInternal("", permSrc, "", permDst, "copy")
			if !permResp.Success {
				t.Fatalf("StartSyncInternal returned error: %s", permResp.Error)
			}
			permJobID := permResp.Data.(*TransferJob).ID
			var finalPerm TransferJob
			for i := 0; i < 60; i++ {
				p := GetTransferProgressInternal(permJobID)
				if p.Success {
					finalPerm = *(p.Data.(*TransferJob))
					if finalPerm.Status == "completed" || finalPerm.Status == "failed" {
						break
					}
				}
				time.Sleep(50 * time.Millisecond)
			}
			if finalPerm.Status != "failed" {
				t.Errorf("Expected sync with unreadable directory to fail instead of silently completing, got status=%q error=%q", finalPerm.Status, finalPerm.Error)
			}
		}
	}

	// 4. ClearCompletedTransfersInternal removes terminal job_* but preserves sync_* jobs
	srcDir := filepath.Join(tmpDir, "sync_ok_src")
	dstDir := filepath.Join(tmpDir, "sync_ok_dst")
	_ = os.MkdirAll(srcDir, 0755)
	_ = os.MkdirAll(dstDir, 0755)
	_ = os.WriteFile(filepath.Join(srcDir, "a.txt"), []byte("hello sync"), 0644)

	syncResp := StartSyncInternal("", srcDir, "", dstDir, "copy")
	if !syncResp.Success {
		t.Fatalf("StartSyncInternal failed: %s", syncResp.Error)
	}
	syncID := syncResp.Data.(*TransferJob).ID
	for i := 0; i < 50; i++ {
		p := GetTransferProgressInternal(syncID)
		if p.Success && p.Data.(*TransferJob).Status == "completed" {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}

	singleSrc := filepath.Join(tmpDir, "single.txt")
	singleDst := filepath.Join(tmpDir, "single_out.txt")
	_ = os.WriteFile(singleSrc, []byte("single"), 0644)
	txResp := StartTransferInternal("", singleSrc, "", singleDst, false)
	txID := txResp.Data.(*TransferJob).ID
	for i := 0; i < 50; i++ {
		p := GetTransferProgressInternal(txID)
		if p.Success && p.Data.(*TransferJob).Status == "completed" {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}

	clearResp := ClearCompletedTransfersInternal()
	if !clearResp.Success {
		t.Fatalf("ClearCompletedTransfersInternal failed: %s", clearResp.Error)
	}
	if txAfter := GetTransferProgressInternal(txID); txAfter.Success {
		t.Errorf("Expected regular transfer job %s to be cleared", txID)
	}
	if syncAfter := GetTransferProgressInternal(syncID); !syncAfter.Success {
		t.Errorf("Expected sync job %s to be preserved across ClearCompletedTransfersInternal, got error: %s", syncID, syncAfter.Error)
	}
}

func waitForTransferDone(t *testing.T, jobID string) TransferJob {
	t.Helper()
	var last TransferJob
	for i := 0; i < 100; i++ {
		p := GetTransferProgressInternal(jobID)
		if p.Success {
			last = *(p.Data.(*TransferJob))
			if last.Status == "completed" || last.Status == "failed" || last.Status == "cancelled" {
				return last
			}
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatalf("Timed out waiting for job %s (last status=%q, err=%q)", jobID, last.Status, last.Error)
	return last
}

func TestStartSyncInternal_ReverseAndBidirectionalMirror(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// Register a local remote to emulate a cloud drive root
	remoteRoot := filepath.Join(tmpDir, "cloud_drive")
	_ = os.MkdirAll(filepath.Join(remoteRoot, "Notes"), 0755)
	opts, _ := json.Marshal(map[string]string{"root": remoteRoot})
	if resp := SetRemoteConfigInternal("test_cloud", "local", string(opts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("test_cloud")

	// --- 1. Reverse Mirror (Remote -> Local) ---
	localReverseDir := filepath.Join(tmpDir, "local_mirror_target")
	_ = os.MkdirAll(localReverseDir, 0755)
	_ = os.WriteFile(filepath.Join(remoteRoot, "Notes", "cloud_note.txt"), []byte("from-cloud-v1"), 0644)
	_ = os.WriteFile(filepath.Join(localReverseDir, "extra_local.txt"), []byte("should-be-removed"), 0644)

	revResp := StartSyncInternal("test_cloud", "Notes", "", localReverseDir, "sync")
	if !revResp.Success {
		t.Fatalf("Reverse StartSyncInternal failed: %s", revResp.Error)
	}
	revJob := waitForTransferDone(t, revResp.Data.(*TransferJob).ID)
	if revJob.Status != "completed" {
		t.Fatalf("Expected reverse sync to complete, got %s (%s)", revJob.Status, revJob.Error)
	}
	gotRev, err := os.ReadFile(filepath.Join(localReverseDir, "cloud_note.txt"))
	if err != nil || string(gotRev) != "from-cloud-v1" {
		t.Fatalf("Expected cloud_note.txt in local folder, got %q (err=%v)", string(gotRev), err)
	}
	if _, err := os.Stat(filepath.Join(localReverseDir, "extra_local.txt")); !os.IsNotExist(err) {
		t.Errorf("Expected extra_local.txt to be removed by reverse mirror sync")
	}

	// --- 2. Bidirectional Mirror (Bisync) ---
	localBiDir := filepath.Join(tmpDir, "bi_local")
	remoteBiSub := filepath.Join(remoteRoot, "Shared")
	workDir := filepath.Join(tmpDir, "bisync_work")
	_ = os.MkdirAll(localBiDir, 0755)
	_ = os.MkdirAll(remoteBiSub, 0755)

	// Initial unique files on each side
	_ = os.WriteFile(filepath.Join(localBiDir, "pc_file.txt"), []byte("pc-initial"), 0644)
	_ = os.WriteFile(filepath.Join(remoteBiSub, "phone_file.txt"), []byte("phone-initial"), 0644)

	biMode := "bisync|" + workDir

	// Pass 1: First-run auto-resync merges both sides without deleting either
	p1 := StartSyncInternal("", localBiDir, "test_cloud", "Shared", biMode)
	if !p1.Success {
		t.Fatalf("Bisync pass 1 failed to start: %s", p1.Error)
	}
	j1 := waitForTransferDone(t, p1.Data.(*TransferJob).ID)
	if j1.Status != "completed" {
		t.Fatalf("Expected bisync pass 1 to complete, got %s (%s)", j1.Status, j1.Error)
	}
	if data, err := os.ReadFile(filepath.Join(localBiDir, "phone_file.txt")); err != nil || string(data) != "phone-initial" {
		t.Fatalf("Pass 1: expected phone_file.txt on local, got %q (err=%v)", string(data), err)
	}
	if data, err := os.ReadFile(filepath.Join(remoteBiSub, "pc_file.txt")); err != nil || string(data) != "pc-initial" {
		t.Fatalf("Pass 1: expected pc_file.txt on remote, got %q (err=%v)", string(data), err)
	}

	// Pass 2: Modify phone_file.txt on cloud (phone edit) AND pc_file.txt on local (PC edit)
	future := time.Now().Add(5 * time.Second)
	_ = os.WriteFile(filepath.Join(remoteBiSub, "phone_file.txt"), []byte("phone-edited-v2"), 0644)
	_ = os.Chtimes(filepath.Join(remoteBiSub, "phone_file.txt"), future, future)
	_ = os.WriteFile(filepath.Join(localBiDir, "pc_file.txt"), []byte("pc-edited-v2"), 0644)
	_ = os.Chtimes(filepath.Join(localBiDir, "pc_file.txt"), future, future)

	p2 := StartSyncInternal("", localBiDir, "test_cloud", "Shared", biMode)
	if !p2.Success {
		t.Fatalf("Bisync pass 2 failed to start: %s", p2.Error)
	}
	j2 := waitForTransferDone(t, p2.Data.(*TransferJob).ID)
	if j2.Status != "completed" {
		t.Fatalf("Expected bisync pass 2 to complete, got %s (%s)", j2.Status, j2.Error)
	}
	if data, err := os.ReadFile(filepath.Join(localBiDir, "phone_file.txt")); err != nil || string(data) != "phone-edited-v2" {
		t.Errorf("Pass 2: expected cloud edit to propagate to local, got %q (err=%v)", string(data), err)
	}
	if data, err := os.ReadFile(filepath.Join(remoteBiSub, "pc_file.txt")); err != nil || string(data) != "pc-edited-v2" {
		t.Errorf("Pass 2: expected local edit to propagate to cloud, got %q (err=%v)", string(data), err)
	}

	// Pass 3: Delete phone_file.txt on cloud -> must delete on local; delete pc_file.txt on local -> must delete on cloud
	_ = os.Remove(filepath.Join(remoteBiSub, "phone_file.txt"))
	_ = os.Remove(filepath.Join(localBiDir, "pc_file.txt"))

	p3 := StartSyncInternal("", localBiDir, "test_cloud", "Shared", biMode)
	if !p3.Success {
		t.Fatalf("Bisync pass 3 failed to start: %s", p3.Error)
	}
	j3 := waitForTransferDone(t, p3.Data.(*TransferJob).ID)
	if j3.Status != "completed" {
		t.Fatalf("Expected bisync pass 3 to complete, got %s (%s)", j3.Status, j3.Error)
	}
	if _, err := os.Stat(filepath.Join(localBiDir, "phone_file.txt")); !os.IsNotExist(err) {
		t.Errorf("Pass 3: expected cloud deletion to propagate to local")
	}
	if _, err := os.Stat(filepath.Join(remoteBiSub, "pc_file.txt")); !os.IsNotExist(err) {
		t.Errorf("Pass 3: expected local deletion to propagate to cloud")
	}
}

func TestListDirectoryInternal_CachedRootFsAndInvalidation(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	rootA := filepath.Join(tmpDir, "root_a")
	rootB := filepath.Join(tmpDir, "root_b")
	_ = os.MkdirAll(filepath.Join(rootA, "Sub1", "Deep"), 0755)
	_ = os.MkdirAll(rootB, 0755)
	_ = os.WriteFile(filepath.Join(rootA, "Sub1", "Deep", "leaf.txt"), []byte("leaf-a"), 0644)
	_ = os.WriteFile(filepath.Join(rootB, "from_b.txt"), []byte("root-b"), 0644)

	optsA, _ := json.Marshal(map[string]string{"root": rootA})
	if resp := SetRemoteConfigInternal("cached_rem", "local", string(optsA)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal A failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("cached_rem")

	// 1. Listing nested directories uses cached root Fs and returns accurate relative paths
	listDeep := ListDirectoryInternal("cached_rem", "Sub1/Deep")
	if !listDeep.Success {
		t.Fatalf("ListDirectoryInternal Sub1/Deep failed: %s", listDeep.Error)
	}
	itemsDeep := listDeep.Data.([]FileItem)
	if len(itemsDeep) != 1 || itemsDeep[0].Name != "leaf.txt" || itemsDeep[0].Path != "Sub1/Deep/leaf.txt" {
		t.Fatalf("Unexpected nested listing: %+v", itemsDeep)
	}

	// 2. MakeDir + DeleteFile share the cached root Fs seamlessly
	if mkResp := MakeDirInternal("cached_rem", "Sub1/Created"); !mkResp.Success {
		t.Fatalf("MakeDirInternal failed: %s", mkResp.Error)
	}
	if _, err := os.Stat(filepath.Join(rootA, "Sub1", "Created")); err != nil {
		t.Fatalf("Expected Sub1/Created to exist on disk: %v", err)
	}
	if delResp := DeleteFileInternal("cached_rem", "Sub1/Created"); !delResp.Success {
		t.Fatalf("DeleteFileInternal failed: %s", delResp.Error)
	}

	// 3. Reconfiguring remote clears cached root Fs immediately
	optsB, _ := json.Marshal(map[string]string{"root": rootB})
	if resp := SetRemoteConfigInternal("cached_rem", "local", string(optsB)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal B failed: %s", resp.Error)
	}
	listB := ListDirectoryInternal("cached_rem", "")
	if !listB.Success {
		t.Fatalf("ListDirectoryInternal after reconfigure failed: %s", listB.Error)
	}
	itemsB := listB.Data.([]FileItem)
	if len(itemsB) != 1 || itemsB[0].Name != "from_b.txt" {
		t.Fatalf("Expected updated root_b contents after cache invalidation, got %+v", itemsB)
	}
}

func TestMoveItemInternal_FilesDirsSameNameAndSecurity(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	rootDir := filepath.Join(tmpDir, "root")
	_ = os.MkdirAll(filepath.Join(rootDir, "docs", "nested"), 0755)
	_ = os.WriteFile(filepath.Join(rootDir, "docs", "alpha.txt"), []byte("alpha-data"), 0644)
	_ = os.WriteFile(filepath.Join(rootDir, "docs", "nested", "inner.txt"), []byte("inner-data"), 0644)

	opts, _ := json.Marshal(map[string]string{"root": rootDir})
	if resp := SetRemoteConfigInternal("move_rem", "local", string(opts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("move_rem")

	// 1. Same-name rename is a safe no-op (no data loss!)
	sameResp := MoveItemInternal("move_rem", "docs/alpha.txt", "docs/alpha.txt", false)
	if !sameResp.Success {
		t.Fatalf("Expected same-name MoveItemInternal to succeed as no-op, got: %s", sameResp.Error)
	}
	if data, err := os.ReadFile(filepath.Join(rootDir, "docs", "alpha.txt")); err != nil || string(data) != "alpha-data" {
		t.Fatalf("Expected alpha.txt to remain intact after same-name rename, got %q (err=%v)", string(data), err)
	}

	// 2. Atomic file rename
	fileResp := MoveItemInternal("move_rem", "docs/alpha.txt", "docs/beta.txt", false)
	if !fileResp.Success {
		t.Fatalf("MoveItemInternal file failed: %s", fileResp.Error)
	}
	if _, err := os.Stat(filepath.Join(rootDir, "docs", "alpha.txt")); !os.IsNotExist(err) {
		t.Errorf("Expected docs/alpha.txt to be removed after move")
	}
	if data, err := os.ReadFile(filepath.Join(rootDir, "docs", "beta.txt")); err != nil || string(data) != "alpha-data" {
		t.Errorf("Expected docs/beta.txt with 'alpha-data', got %q (err=%v)", string(data), err)
	}

	// 3. Atomic directory rename (with nested files preserved)
	dirResp := MoveItemInternal("move_rem", "docs/nested", "docs/nested_renamed", true)
	if !dirResp.Success {
		t.Fatalf("MoveItemInternal dir failed: %s", dirResp.Error)
	}
	if _, err := os.Stat(filepath.Join(rootDir, "docs", "nested")); !os.IsNotExist(err) {
		t.Errorf("Expected docs/nested to be removed after dir move")
	}
	if data, err := os.ReadFile(filepath.Join(rootDir, "docs", "nested_renamed", "inner.txt")); err != nil || string(data) != "inner-data" {
		t.Errorf("Expected nested_renamed/inner.txt to exist, got %q (err=%v)", string(data), err)
	}

	// 4. Reject moving directory into itself
	intoSelf := MoveItemInternal("move_rem", "docs", "docs/sub_into_self", true)
	if intoSelf.Success {
		t.Error("Expected MoveItemInternal moving directory into itself to fail")
	}

	// 5. Reject path traversal '..'
	if trav := MoveItemInternal("move_rem", "docs/beta.txt", "../escaped.txt", false); trav.Success {
		t.Error("Expected MoveItemInternal with '..' dstPath to fail")
	}
	if travSrc := MoveItemInternal("move_rem", "../outside.txt", "docs/x.txt", false); travSrc.Success {
		t.Error("Expected MoveItemInternal with '..' srcPath to fail")
	}
}

func TestSecurity_PathTraversalAndSetRemoteClearsStaleKeys(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	rootDir := filepath.Join(tmpDir, "sandbox")
	_ = os.MkdirAll(rootDir, 0755)
	opts, _ := json.Marshal(map[string]string{"root": rootDir, "extra_secret": "old_secret"})
	if resp := SetRemoteConfigInternal("sec_rem", "local", string(opts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("sec_rem")

	// makeFsTarget clamps '..' inside root
	target := makeFsTarget("sec_rem", "../../etc/passwd")
	if strings.Contains(target, "..") {
		t.Errorf("Expected makeFsTarget to eliminate '..' segments, got %q", target)
	}
	if !strings.HasPrefix(target, "sec_rem:"+strings.TrimSuffix(rootDir, "/")) {
		t.Errorf("Expected makeFsTarget to stay under rootDir %q, got %q", rootDir, target)
	}

	// Direct RPCs reject '..'
	if r := ListDirectoryInternal("sec_rem", "../outside"); r.Success {
		t.Error("Expected ListDirectoryInternal with '..' to fail")
	}
	if r := DeleteFileInternal("sec_rem", "../outside.txt"); r.Success {
		t.Error("Expected DeleteFileInternal with '..' to fail")
	}
	if r := MakeDirInternal("sec_rem", "../evil_dir"); r.Success {
		t.Error("Expected MakeDirInternal with '..' to fail")
	}

	// Overwriting a remote clears stale keys from prior config
	opts2, _ := json.Marshal(map[string]string{"root": rootDir})
	if resp := SetRemoteConfigInternal("sec_rem", "local", string(opts2)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal overwrite failed: %s", resp.Error)
	}
	if _, stillHasOld := getMemStorage().GetValue("sec_rem", "extra_secret"); stillHasOld {
		t.Error("Expected SetRemoteConfigInternal overwrite to clear stale keys like 'extra_secret'")
	}
}

func TestScopedSymlinks_BrowseWorksWhileSyncAndSearchDoNotFollow(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	outsideDir := filepath.Join(tmpDir, "outside_secret")
	insideDir := filepath.Join(tmpDir, "inside_root")
	syncDst := filepath.Join(tmpDir, "sync_dst")
	_ = os.MkdirAll(outsideDir, 0755)
	_ = os.MkdirAll(insideDir, 0755)
	_ = os.MkdirAll(syncDst, 0755)

	outsideFile := filepath.Join(outsideDir, "ssh_key.txt")
	_ = os.WriteFile(outsideFile, []byte("SECRET_KEY"), 0644)
	_ = os.WriteFile(filepath.Join(insideDir, "normal.txt"), []byte("normal"), 0644)

	linkToOutsideDir := filepath.Join(insideDir, "linked_outside")
	if err := os.Symlink(outsideDir, linkToOutsideDir); err != nil {
		t.Skipf("Skipping symlink policy test: %v", err)
	}

	opts, _ := json.Marshal(map[string]string{"root": insideDir})
	if resp := SetRemoteConfigInternal("sym_local", "local", string(opts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("sym_local")

	// 1. Non-recursive local directory browsing MUST still list symlinked directory
	listResp := ListDirectoryInternal("sym_local", "")
	if !listResp.Success {
		t.Fatalf("ListDirectoryInternal failed: %s", listResp.Error)
	}
	foundLink := false
	for _, it := range listResp.Data.([]FileItem) {
		if it.Name == "linked_outside" && it.IsDir {
			foundLink = true
		}
	}
	if !foundLink {
		t.Errorf("Expected non-recursive ListDirectoryInternal on local remote to list symlinked directory 'linked_outside'")
	}

	// 2. Recursive Search MUST NOT follow symlink to outsideDir
	reqSearch, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"sym_local"},
		"query":        "ssh_key",
		"include_dirs": false,
	})
	startSearch := StartSearchInternal(string(reqSearch))
	if !startSearch.Success {
		t.Fatalf("StartSearchInternal failed: %s", startSearch.Error)
	}
	snap := waitForSearchCompletion(t, startSearch.Data.(SearchStartResponse).JobID)
	if len(snap.Results) != 0 {
		t.Errorf("Expected recursive search NOT to follow symlink into outsideDir, got %+v", snap.Results)
	}
	_ = ClearSearchInternal(snap.JobID)

	// 3. Recursive Sync MUST NOT copy files through symlinked outside directory
	syncResp := StartSyncInternal("", insideDir, "", syncDst, "copy")
	if !syncResp.Success {
		t.Fatalf("StartSyncInternal failed: %s", syncResp.Error)
	}
	syncJob := waitForTransferDone(t, syncResp.Data.(*TransferJob).ID)
	if syncJob.Status != "completed" {
		t.Fatalf("Expected sync to complete, got %s (%s)", syncJob.Status, syncJob.Error)
	}
	if _, err := os.Stat(filepath.Join(syncDst, "normal.txt")); err != nil {
		t.Errorf("Expected normal.txt to be copied to syncDst: %v", err)
	}
	if _, err := os.Stat(filepath.Join(syncDst, "linked_outside", "ssh_key.txt")); !os.IsNotExist(err) {
		t.Errorf("Expected symlinked outside file NOT to be dereferenced/copied during recursive sync")
	}
}

func TestMemorySafety_ConcurrentConfigStatsDeleteAndIncrementalSearch(t *testing.T) {
	InitRcloneInternal("")

	// 1. Concurrent access to currentMemStorage under -race
	var wg sync.WaitGroup
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			name := "race_rem_" + string(rune('a'+idx))
			_ = SetRemoteConfigInternal(name, "local", `{}`)
			_ = ListRemotesInternal()
			_ = ExportConfigInMemoryInternal()
			_ = DeleteRemoteInternal(name)
		}(i)
	}
	wg.Wait()

	// 2. StatsGroup is deleted after transfer completion
	tmpDir := t.TempDir()
	src := filepath.Join(tmpDir, "s.txt")
	dst := filepath.Join(tmpDir, "d.txt")
	_ = os.WriteFile(src, []byte("hello"), 0644)
	txResp := StartTransferInternal("", src, "", dst, false)
	if !txResp.Success {
		t.Fatalf("StartTransferInternal failed: %s", txResp.Error)
	}
	txID := txResp.Data.(*TransferJob).ID
	doneJob := waitForTransferDone(t, txID)
	if doneJob.Status != "completed" {
		t.Fatalf("Expected transfer completed, got %s", doneJob.Status)
	}
	// Give defer deleteStatsGroup a brief moment after lock release
	time.Sleep(30 * time.Millisecond)
	if groupListCall := rc.Calls.Get("core/group-list"); groupListCall != nil {
		out, err := groupListCall.Fn(context.Background(), rc.Params{})
		if err == nil {
			if groups, ok := out["groups"].([]string); ok {
				for _, g := range groups {
					if g == txID {
						t.Errorf("Expected stats group %q to be deleted after transfer completion", txID)
					}
				}
			}
		}
	}
	_ = ClearCompletedTransfersInternal()

	// 3. Incremental search status polling (GetSearchStatusSinceInternal) + minSize=0 with include_dirs=true
	searchDir := filepath.Join(tmpDir, "inc_search")
	_ = os.MkdirAll(filepath.Join(searchDir, "match_folder"), 0755)
	_ = os.WriteFile(filepath.Join(searchDir, "match_1.txt"), []byte("1"), 0644)
	_ = os.WriteFile(filepath.Join(searchDir, "match_2.txt"), []byte("2"), 0644)
	opts, _ := json.Marshal(map[string]string{"root": searchDir})
	SetRemoteConfigInternal("inc_local", "local", string(opts))
	defer DeleteRemoteInternal("inc_local")

	reqInc, _ := json.Marshal(map[string]interface{}{
		"remotes":      []string{"inc_local"},
		"query":        "match_",
		"min_size":     0,
		"include_dirs": true,
	})
	startInc := StartSearchInternal(string(reqInc))
	if !startInc.Success {
		t.Fatalf("StartSearchInternal failed: %s", startInc.Error)
	}
	jobID := startInc.Data.(SearchStartResponse).JobID
	fullSnap := waitForSearchCompletion(t, jobID)
	if fullSnap.TotalResults != 3 || len(fullSnap.Results) != 3 {
		t.Fatalf("Expected 3 results (2 files + 1 dir with min_size=0), got total=%d len=%d (%+v)",
			fullSnap.TotalResults, len(fullSnap.Results), fullSnap.Results)
	}

	deltaResp := GetSearchStatusSinceInternal(jobID, 2)
	if !deltaResp.Success {
		t.Fatalf("GetSearchStatusSinceInternal failed: %s", deltaResp.Error)
	}
	deltaSnap := deltaResp.Data.(SearchJobSnapshot)
	if deltaSnap.Offset != 2 || deltaSnap.TotalResults != 3 || len(deltaSnap.Results) != 1 {
		t.Errorf("Expected delta offset=2, total=3, len=1; got offset=%d, total=%d, len=%d",
			deltaSnap.Offset, deltaSnap.TotalResults, len(deltaSnap.Results))
	}
	_ = ClearSearchInternal(jobID)

	// 4. resolveBisyncWorkdir creates 0700 directory
	biDir := filepath.Join(tmpDir, "private_bisync")
	gotBi := resolveBisyncWorkdir(biDir)
	if gotBi != biDir {
		t.Fatalf("Expected bisync workdir %q, got %q", biDir, gotBi)
	}
	if fi, err := os.Stat(gotBi); err != nil {
		t.Fatalf("Stat failed on bisync workdir: %v", err)
	} else if runtime.GOOS != "windows" && fi.Mode().Perm() != 0700 {
		t.Errorf("Expected bisync workdir permissions 0700, got %04o", fi.Mode().Perm())
	}
}

func TestDeleteFileInternal_CryptFoldersAndLocalSymlinks(t *testing.T) {
	InitRcloneInternal("")
	tmpDir := t.TempDir()

	// 1. Crypt remote: deleting empty & non-empty folders must succeed via List+Purge fallback
	rawVaultDir := filepath.Join(tmpDir, "raw_vault")
	_ = os.MkdirAll(rawVaultDir, 0755)

	baseOpts, _ := json.Marshal(map[string]string{"root": rawVaultDir})
	if resp := SetRemoteConfigInternal("del_base", "local", string(baseOpts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal del_base failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("del_base")

	obscuredPw, err := obscure.Obscure("super-secret-pass")
	if err != nil {
		t.Fatalf("obscure password failed: %v", err)
	}
	cryptOpts, _ := json.Marshal(map[string]string{
		"remote":                  "del_base:",
		"filename_encryption":     "standard",
		"directory_name_encryption": "true",
		"password":                obscuredPw,
	})
	if resp := SetRemoteConfigInternal("del_vault", "crypt", string(cryptOpts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal del_vault failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("del_vault")

	if resp := MakeDirInternal("del_vault", "EmptyFolder"); !resp.Success {
		t.Fatalf("MakeDirInternal EmptyFolder failed: %s", resp.Error)
	}
	if resp := MakeDirInternal("del_vault", "NonEmptyFolder"); !resp.Success {
		t.Fatalf("MakeDirInternal NonEmptyFolder failed: %s", resp.Error)
	}
	srcFile := filepath.Join(tmpDir, "secret.txt")
	_ = os.WriteFile(srcFile, []byte("top secret"), 0644)
	if resp := CopyFileInternal("", srcFile, "del_vault", "NonEmptyFolder/secret.txt"); !resp.Success {
		t.Fatalf("CopyFileInternal into crypt folder failed: %s", resp.Error)
	}

	if resp := DeleteFileInternal("del_vault", "EmptyFolder"); !resp.Success {
		t.Fatalf("DeleteFileInternal on crypt EmptyFolder failed: %s", resp.Error)
	}
	if resp := DeleteFileInternal("del_vault", "NonEmptyFolder"); !resp.Success {
		t.Fatalf("DeleteFileInternal on crypt NonEmptyFolder failed: %s", resp.Error)
	}
	if resp := DeleteFileInternal("del_vault", "DoesNotExist"); resp.Success {
		t.Errorf("Expected DeleteFileInternal on nonexistent crypt path to fail")
	}

	// 2. Local remote: deleting symlinks removes ONLY the symlink, preserving targets
	localRoot := filepath.Join(tmpDir, "local_root")
	targetDir := filepath.Join(tmpDir, "target_dir")
	_ = os.MkdirAll(localRoot, 0755)
	_ = os.MkdirAll(targetDir, 0755)
	targetFile := filepath.Join(targetDir, "keep_me.txt")
	_ = os.WriteFile(targetFile, []byte("must survive"), 0644)

	fileLink := filepath.Join(localRoot, "link_to_file.txt")
	dirLink := filepath.Join(localRoot, "link_to_dir")
	if err := os.Symlink(targetFile, fileLink); err != nil {
		t.Skipf("Skipping symlink delete test: %v", err)
	}
	if err := os.Symlink(targetDir, dirLink); err != nil {
		t.Skipf("Skipping dir symlink delete test: %v", err)
	}

	localOpts, _ := json.Marshal(map[string]string{"root": localRoot})
	if resp := SetRemoteConfigInternal("del_local", "local", string(localOpts)); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal del_local failed: %s", resp.Error)
	}
	defer DeleteRemoteInternal("del_local")

	if resp := DeleteFileInternal("del_local", "link_to_file.txt"); !resp.Success {
		t.Fatalf("DeleteFileInternal on file symlink failed: %s", resp.Error)
	}
	if _, err := os.Lstat(fileLink); !os.IsNotExist(err) {
		t.Errorf("Expected file symlink to be removed")
	}
	if _, err := os.Stat(targetFile); err != nil {
		t.Errorf("Expected symlink target file to remain intact: %v", err)
	}

	if resp := DeleteFileInternal("del_local", "link_to_dir"); !resp.Success {
		t.Fatalf("DeleteFileInternal on dir symlink failed: %s", resp.Error)
	}
	if _, err := os.Lstat(dirLink); !os.IsNotExist(err) {
		t.Errorf("Expected dir symlink to be removed")
	}
	if _, err := os.Stat(targetFile); err != nil {
		t.Errorf("Expected file inside symlinked target dir to remain intact: %v", err)
	}
}

func TestDriveDefaultExportFormats_IncludesLinkHtmlWithoutMutatingIni(t *testing.T) {
	InitRcloneInternal("")

	// 1. Existing Google Drive remote loaded from INI gets docx,xlsx,pptx,svg,link.html by default.
	iniInput := `
[gdrive_default]
type = drive
token = {"access_token":"abc"}

[gdrive_custom]
type = drive
export_formats = pdf

[gdrive_legacy]
type = drive
formats = odt,ods

[my_dropbox]
type = dropbox
token = {"access_token":"xyz"}
`
	if resp := LoadConfigInMemoryInternal(iniInput); !resp.Success {
		t.Fatalf("LoadConfigInMemoryInternal failed: %s", resp.Error)
	}

	mem := getMemStorage()
	if got, ok := mem.GetValue("gdrive_default", "export_formats"); !ok || got != defaultDriveExportFormats {
		t.Fatalf("gdrive_default export_formats = (%q, %v), want (%q, true)", got, ok, defaultDriveExportFormats)
	}
	if got, ok := mem.GetValue("gdrive_custom", "export_formats"); !ok || got != "pdf" {
		t.Fatalf("gdrive_custom export_formats = (%q, %v), want (\"pdf\", true)", got, ok)
	}
	if got, ok := mem.GetValue("gdrive_legacy", "export_formats"); ok || got != "" {
		t.Fatalf("gdrive_legacy export_formats = (%q, %v), want (\"\", false) when legacy formats is set", got, ok)
	}
	if got, ok := mem.GetValue("my_dropbox", "export_formats"); ok || got != "" {
		t.Fatalf("my_dropbox export_formats = (%q, %v), want (\"\", false)", got, ok)
	}

	// Serialized INI must stay clean and not inject export_formats into gdrive_default.
	serialized, err := mem.Serialize()
	if err != nil {
		t.Fatalf("Serialize failed: %v", err)
	}
	if strings.Contains(serialized, "link.html") {
		t.Fatalf("Expected Serialize() not to persist virtual defaultDriveExportFormats, got:\n%s", serialized)
	}

	// 2. Newly configured Google Drive remote via SetRemoteConfigInternal also gets the default.
	if resp := SetRemoteConfigInternal("gdrive_new", "drive", `{"token":"{\"access_token\":\"new\"}"}`); !resp.Success {
		t.Fatalf("SetRemoteConfigInternal failed: %s", resp.Error)
	}
	if got, ok := mem.GetValue("gdrive_new", "export_formats"); !ok || got != defaultDriveExportFormats {
		t.Fatalf("gdrive_new export_formats = (%q, %v), want (%q, true)", got, ok, defaultDriveExportFormats)
	}
}

func TestPreserveDriveLinkExtension(t *testing.T) {
	tests := []struct {
		src  string
		dst  string
		want string
	}{
		{"Copia di Lofoten Public.link.html", "Lofoten 2026", "Lofoten 2026.link.html"},
		{"Trips/Copia di Lofoten Public.link.html", "Trips/Lofoten 2026.link.html", "Trips/Lofoten 2026.link.html"},
		{"Trips/Map.link.html", "Trips/NewMap.LINK.HTML", "Trips/NewMap.link.html"},
		{"Trips/Doc.docx", "Trips/NewDoc.docx", "Trips/NewDoc.docx"},
		{"Trips/Photo.jpg", "Trips/Renamed", "Trips/Renamed"},
	}
	for _, tc := range tests {
		if got := preserveDriveLinkExtension(tc.src, tc.dst); got != tc.want {
			t.Errorf("preserveDriveLinkExtension(%q, %q) = %q, want %q", tc.src, tc.dst, got, tc.want)
		}
	}
}

func TestSplitRemoteOrLocalPath(t *testing.T) {
	tests := []struct {
		name     string
		remote   string
		raw      string
		wantDir  string
		wantFile string
		wantSl   bool
	}{
		{"win_file", "", `C:\Users\Leo\photo.jpg`, "C:/Users/Leo/", "photo.jpg", false},
		{"win_root_file", "", `C:\photo.jpg`, "C:/", "photo.jpg", false},
		{"win_root_only", "", `C:\`, "C:/", "", true},
		{"win_dir_trailing", "", `D:\Backup\2026\`, "D:/Backup/2026", "", true},
		{"win_lowercase_drive", "", `c:\sub\file.txt`, "c:/sub/", "file.txt", false},
		{"win_drive_rel_file", "", `C:file.txt`, "C:", "file.txt", false},
		{"win_unc_file", "", `\\server\share\docs\doc.pdf`, "//server/share/docs/", "doc.pdf", false},
		{"win_unc_dir", "", `\\server\share\docs\`, "//server/share/docs", "", true},
		{"posix_abs_file", "", "/home/leo/photo.jpg", "/home/leo/", "photo.jpg", false},
		{"posix_abs_dir", "", "/home/leo/docs/", "/home/leo/", "docs", true},
		{"remote_rel_file", "gdrive", "Trips/2026/map.pdf", "Trips/2026/", "map.pdf", false},
		{"remote_root_file", "gdrive", "map.pdf", "", "map.pdf", false},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			gotDir, gotFile, gotSl := splitRemoteOrLocalPath(tc.remote, tc.raw)
			if gotDir != tc.wantDir || gotFile != tc.wantFile || gotSl != tc.wantSl {
				t.Errorf("splitRemoteOrLocalPath(%q, %q) = (%q, %q, %v), want (%q, %q, %v)",
					tc.remote, tc.raw, gotDir, gotFile, gotSl, tc.wantDir, tc.wantFile, tc.wantSl)
			}
		})
	}
}

func TestMakeFsTarget_WindowsDriveLetters(t *testing.T) {
	InitRcloneInternal("")
	mem := getMemStorage()
	mem.SetValue("win_c", "type", "local")
	mem.SetValue("win_c", "root", `C:\`)
	mem.SetValue("win_d", "type", "local")
	mem.SetValue("win_d", "root", `D:\Backup`)
	defer func() {
		mem.DeleteSection("win_c")
		mem.DeleteSection("win_d")
	}()

	tests := []struct {
		remote string
		path   string
		want   string
	}{
		{"win_c", "", "win_c:C:/"},
		{"win_c", `C:\`, "win_c:C:/"},
		{"win_c", `c:\Users\Leo\photo.jpg`, "win_c:C:/Users/Leo/photo.jpg"},
		{"win_c", "Users/Leo/photo.jpg", "win_c:C:/Users/Leo/photo.jpg"},
		{"win_d", "", "win_d:D:/Backup/"},
		{"win_d", `D:\Backup`, "win_d:D:/Backup/"},
		{"win_d", `d:\Backup\sub\file.txt`, "win_d:D:/Backup/sub/file.txt"},
		{"win_d", `sub\file.txt`, "win_d:D:/Backup/sub/file.txt"},
	}

	for _, tc := range tests {
		if got := makeFsTarget(tc.remote, tc.path); got != tc.want {
			t.Errorf("makeFsTarget(%q, %q) = %q, want %q", tc.remote, tc.path, got, tc.want)
		}
	}
}

func TestResolveRemoteFsAndRelPath_WindowsDriveNormalization(t *testing.T) {
	InitRcloneInternal("")
	mem := getMemStorage()
	mem.SetValue("win_sub", "type", "local")
	mem.SetValue("win_sub", "root", t.TempDir())
	defer mem.DeleteSection("win_sub")

	if got := currentUserSuffix(); got == "" {
		t.Fatalf("expected non-empty currentUserSuffix()")
	}
	if !isWindowsDrivePath(`C:\Users`) || !isWindowsDrivePath("d:/data") || isWindowsDrivePath("/home/user") || isWindowsDrivePath("1:/bad") {
		t.Fatalf("isWindowsDrivePath returned unexpected result")
	}

	// Verify resolveRemoteFsAndRelPath cleanly resolves case-insensitive Windows drive prefix
	// without panicking or dropping backslashes.
	winRoot := `C:\Data`
	mem.SetValue("win_c_test", "type", "local")
	mem.SetValue("win_c_test", "root", winRoot)
	defer mem.DeleteSection("win_c_test")

	// On non-Windows hosts rclone local fs may treat "C:/Data" as relative or valid, so assert
	// normalized target directly for cross-platform determinism.
	_, _, target, _ := resolveRemoteFsAndRelPath(context.Background(), "win_c_test", `c:\Data\folder\file.txt`)
	if target != "win_c_test:C:/Data/folder/file.txt" {
		t.Errorf("resolveRemoteFsAndRelPath target = %q, want %q", target, "win_c_test:C:/Data/folder/file.txt")
	}
	_, _, otherDriveTarget, _ := resolveRemoteFsAndRelPath(context.Background(), "win_c_test", `D:\Other\file.txt`)
	if !strings.HasPrefix(otherDriveTarget, "win_c_test:C:/Data/") {
		t.Errorf("unexpected target for other Windows drive: %q", otherDriveTarget)
	}
}

func TestTrimMemoryInternal(t *testing.T) {
	InitRcloneInternal("")

	// 1. Idle non-aggressive trim clears caches.
	resp := TrimMemoryInternal(false)
	if !resp.Success {
		t.Fatalf("TrimMemoryInternal(false) failed: %s", resp.Error)
	}
	data, ok := resp.Data.(map[string]interface{})
	if !ok {
		t.Fatalf("expected map response data, got %T", resp.Data)
	}
	if data["busy"] != false || data["caches_cleared"] != true || data["aggressive"] != false {
		t.Fatalf("unexpected idle non-aggressive result: %+v", data)
	}

	// 2. Idle aggressive trim also succeeds and clears auth/provider caches.
	respAgg := TrimMemoryInternal(true)
	if !respAgg.Success {
		t.Fatalf("TrimMemoryInternal(true) failed: %s", respAgg.Error)
	}
	dataAgg := respAgg.Data.(map[string]interface{})
	if dataAgg["busy"] != false || dataAgg["caches_cleared"] != true || dataAgg["aggressive"] != true {
		t.Fatalf("unexpected idle aggressive result: %+v", dataAgg)
	}

	// 3. Active transfer protects caches while still running GC/FreeOSMemory.
	globalTransferManager.mu.Lock()
	globalTransferManager.jobs["trim_test_running"] = &TransferJob{
		ID:     "trim_test_running",
		Status: "running",
	}
	globalTransferManager.mu.Unlock()
	defer func() {
		globalTransferManager.mu.Lock()
		delete(globalTransferManager.jobs, "trim_test_running")
		globalTransferManager.mu.Unlock()
	}()

	respBusy := TrimMemoryInternal(true)
	if !respBusy.Success {
		t.Fatalf("TrimMemoryInternal(true) while busy failed: %s", respBusy.Error)
	}
	dataBusy := respBusy.Data.(map[string]interface{})
	if dataBusy["busy"] != true || dataBusy["caches_cleared"] != false {
		t.Fatalf("expected caches preserved while transfer active, got: %+v", dataBusy)
	}
}




