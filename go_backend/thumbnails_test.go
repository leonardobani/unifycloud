package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/rclone/rclone/fs/config/obscure"
)

func sampleValidJPEG(size int) []byte {
	if size < 40 {
		size = 40
	}
	b := make([]byte, size)
	b[0] = 0xFF
	b[1] = 0xD8
	b[2] = 0xFF
	b[3] = 0xE0
	b[size-2] = 0xFF
	b[size-1] = 0xD9
	return b
}

func sampleValidPNG() []byte {
	return []byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D}
}

func validTestOAuthTokenJSON() string {
	tok := map[string]interface{}{
		"access_token": "test-access-token",
		"token_type":   "Bearer",
		"expiry":       time.Now().Add(2 * time.Hour).UTC().Format(time.RFC3339),
	}
	b, _ := json.Marshal(tok)
	return string(b)
}

func buildTestJpegWithExifThumb(order binary.ByteOrder, embeddedThumb []byte) []byte {
	// Build minimal TIFF payload:
	// [0..8]   header: II/MM + 42 + IFD0 offset (8)
	// [8..10]  IFD0 count = 0
	// [10..14] nextIFD (IFD1) offset = 14
	// [14..16] IFD1 count = 2
	// [16..28] Tag 0x0201 (JPEGInterchangeFormat) = 44
	// [28..40] Tag 0x0202 (JPEGInterchangeFormatLength) = len(embeddedThumb)
	// [40..44] IFD1 next offset = 0
	// [44..]   embeddedThumb
	thumbOffset := uint32(44)
	tiff := make([]byte, int(thumbOffset)+len(embeddedThumb))
	if order == binary.LittleEndian {
		tiff[0], tiff[1] = 'I', 'I'
	} else {
		tiff[0], tiff[1] = 'M', 'M'
	}
	order.PutUint16(tiff[2:4], 42)
	order.PutUint32(tiff[4:8], 8)

	// IFD0: 0 entries, next IFD = 14
	order.PutUint16(tiff[8:10], 0)
	order.PutUint32(tiff[10:14], 14)

	// IFD1: 2 entries
	order.PutUint16(tiff[14:16], 2)
	// Entry 1: tag 0x0201, type LONG(4), count 1, value thumbOffset
	order.PutUint16(tiff[16:18], 0x0201)
	order.PutUint16(tiff[18:20], 4)
	order.PutUint32(tiff[20:24], 1)
	order.PutUint32(tiff[24:28], thumbOffset)
	// Entry 2: tag 0x0202, type LONG(4), count 1, value len(embeddedThumb)
	order.PutUint16(tiff[28:30], 0x0202)
	order.PutUint16(tiff[30:32], 4)
	order.PutUint32(tiff[32:36], 1)
	order.PutUint32(tiff[36:40], uint32(len(embeddedThumb)))
	// Next IFD = 0
	order.PutUint32(tiff[40:44], 0)
	copy(tiff[44:], embeddedThumb)

	app1Payload := append([]byte{'E', 'x', 'i', 'f', 0x00, 0x00}, tiff...)
	segLen := uint16(len(app1Payload) + 2)

	var out bytes.Buffer
	out.Write([]byte{0xFF, 0xD8, 0xFF, 0xE1})
	var lenBytes [2]byte
	binary.BigEndian.PutUint16(lenBytes[:], segLen)
	out.Write(lenBytes[:])
	out.Write(app1Payload)
	// Append SOS marker + dummy full image body
	out.Write([]byte{0xFF, 0xDA, 0x00, 0x08, 0x01, 0x02, 0x03, 0x04, 0xFF, 0xD9})
	return out.Bytes()
}

func TestExtractExifJpegThumbnail_LittleAndBigEndian(t *testing.T) {
	expected := sampleValidJPEG(64)

	for _, tc := range []struct {
		name  string
		order binary.ByteOrder
	}{
		{"little-endian II", binary.LittleEndian},
		{"big-endian MM", binary.BigEndian},
	} {
		t.Run(tc.name, func(t *testing.T) {
			jpegData := buildTestJpegWithExifThumb(tc.order, expected)
			got, ok := extractExifJpegThumbnail(jpegData)
			if !ok {
				t.Fatalf("expected EXIF thumbnail to be extracted for %s", tc.name)
			}
			if !bytes.Equal(got, expected) {
				t.Fatalf("extracted thumbnail bytes mismatch: got %d bytes, want %d bytes", len(got), len(expected))
			}
		})
	}
}

func TestExtractExifJpegThumbnail_RejectsNonJpegAndCorrupt(t *testing.T) {
	if _, ok := extractExifJpegThumbnail([]byte("<html>not a jpeg</html>")); ok {
		t.Fatal("expected HTML payload to be rejected")
	}
	if _, ok := extractExifJpegThumbnail(sampleValidJPEG(40)); ok {
		t.Fatal("expected JPEG without APP1 Exif to return false")
	}
}

func TestEscapeDropboxHeaderJSON(t *testing.T) {
	raw := `{"path":"/Foto caffè 🏖️.jpg"}`
	escaped := escapeDropboxHeaderJSON(raw)
	if !strings.Contains(escaped, `\u00e8`) {
		t.Fatalf("expected accented character to be \\uXXXX escaped, got: %s", escaped)
	}
	if !strings.Contains(escaped, `\ud83c\udfd6`) {
		t.Fatalf("expected emoji to be UTF-16 surrogate escaped, got: %s", escaped)
	}
	for i := 0; i < len(escaped); i++ {
		if escaped[i] > 0x7F {
			t.Fatalf("escaped header must be pure ASCII, found byte 0x%x", escaped[i])
		}
	}
}

func TestBuildNextcloudPreviewURL(t *testing.T) {
	got, ok := buildNextcloudPreviewURL("https://cloud.example.com/nextcloud/remote.php/dav/files/alice/Work", "Photos/cat.jpg", 256)
	if !ok {
		t.Fatal("expected Nextcloud preview URL to build cleanly")
	}
	if !strings.HasPrefix(got, "https://cloud.example.com/nextcloud/index.php/core/preview?") {
		t.Fatalf("unexpected Nextcloud preview base URL: %s", got)
	}
	if !strings.Contains(got, "file=%2FWork%2FPhotos%2Fcat.jpg") {
		t.Fatalf("expected combined subpath in query, got: %s", got)
	}
	if !strings.Contains(got, "x=256") || !strings.Contains(got, "y=256") || !strings.Contains(got, "a=true") {
		t.Fatalf("expected x/y/a query params, got: %s", got)
	}
}

func TestGetThumbnail_GoogleDrive_ResizesAndHandlesBearerFallback(t *testing.T) {
	expectedThumb := sampleValidJPEG(96)
	var gotThumbQuery string
	var imgAttempts int

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/drive/v3/files/file123"):
			if r.Header.Get("Authorization") != "Bearer test-access-token" {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"hasThumbnail":  true,
				"thumbnailLink": "http://" + r.Host + "/cdn/thumb=s220",
			})
		case strings.HasPrefix(r.URL.Path, "/cdn/thumb"):
			imgAttempts++
			gotThumbQuery = r.URL.Path
			// Simulate Google CDN rejecting Authorization header on first try, succeeding unsigned.
			if r.Header.Get("Authorization") != "" {
				w.WriteHeader(http.StatusForbidden)
				return
			}
			w.Header().Set("Content-Type", "image/jpeg")
			_, _ = w.Write(expectedThumb)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	prevBase := driveAPIBaseURL
	driveAPIBaseURL = srv.URL
	defer func() { driveAPIBaseURL = prevBase }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_gdrive_thumb", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_gdrive_thumb")

	resp := GetThumbnailInternal("test_gdrive_thumb", "Docs/report.pdf", "file123", 256, true)
	if !resp.Success {
		t.Fatalf("expected success, got error: %s", resp.Error)
	}
	res, ok := resp.Data.(ThumbnailResult)
	if !ok {
		t.Fatalf("unexpected data type: %T", resp.Data)
	}
	if res.Source != "drive" || res.MimeType != "image/jpeg" {
		t.Fatalf("unexpected thumbnail result metadata: %+v", res)
	}
	decoded, err := base64.StdEncoding.DecodeString(res.BytesBase64)
	if err != nil || !bytes.Equal(decoded, expectedThumb) {
		t.Fatalf("decoded thumbnail bytes mismatch (err=%v)", err)
	}
	if gotThumbQuery != "/cdn/thumb=s256" {
		t.Fatalf("expected =s220 to be resized to =s256, got %q", gotThumbQuery)
	}
	if imgAttempts != 2 {
		t.Fatalf("expected 2 image fetch attempts (auth + unsigned fallback), got %d", imgAttempts)
	}
}

func TestGetThumbnail_OneDrive_StripsAuthOnCrossHostRedirectAndFallsBackToMedium(t *testing.T) {
	expectedThumb := sampleValidPNG()
	var cdnSawAuth string

	cdnSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		cdnSawAuth = r.Header.Get("Authorization")
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write(expectedThumb)
	}))
	defer cdnSrv.Close()

	graphSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-access-token" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		// Reject custom c256x256 to exercise automatic fallback to medium.
		if strings.Contains(r.URL.Path, "/thumbnails/0/c256x256/content") {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if r.URL.Path == "/v1.0/drives/drv1/items/itm9/thumbnails/0/medium/content" {
			http.Redirect(w, r, cdnSrv.URL+"/img.png", http.StatusFound)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer graphSrv.Close()

	prevGlobal := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = graphSrv.URL
	defer func() { oneDriveGraphBase["global"] = prevGlobal }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_od_thumb", map[string]string{
		"type":     "onedrive",
		"drive_id": "drv1",
		"token":    validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_od_thumb")

	resp := GetThumbnailInternal("test_od_thumb", "Videos/clip.mp4", "itm9", 256, true)
	if !resp.Success {
		t.Fatalf("expected success, got error: %s", resp.Error)
	}
	res := resp.Data.(ThumbnailResult)
	if res.Source != "onedrive" || res.MimeType != "image/png" {
		t.Fatalf("unexpected OneDrive thumbnail result: %+v", res)
	}
	if cdnSawAuth != "" {
		t.Fatalf("expected Authorization header to be stripped on cross-host CDN redirect, got %q", cdnSawAuth)
	}
}

func TestGetThumbnail_Dropbox_ImageSucceedsAndPdfSkipsWithoutNetwork(t *testing.T) {
	expectedThumb := sampleValidJPEG(80)
	var apiHits int
	var receivedArg string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		apiHits++
		receivedArg = r.Header.Get("Dropbox-API-Arg")
		if r.Header.Get("Authorization") != "Bearer test-access-token" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write(expectedThumb)
	}))
	defer srv.Close()

	prevURL := dropboxContentURL
	dropboxContentURL = srv.URL
	defer func() { dropboxContentURL = prevURL }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_dbx_thumb", map[string]string{
		"type":  "dropbox",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_dbx_thumb")

	// PDF must return unsupported immediately with 0 network requests.
	pdfResp := GetThumbnailInternal("test_dbx_thumb", "Docs/manual.pdf", "", 256, true)
	if !pdfResp.Success || pdfResp.Data.(ThumbnailResult).Source != "unsupported" {
		t.Fatalf("expected Dropbox PDF to skip cleanly, got %+v", pdfResp)
	}
	if apiHits != 0 {
		t.Fatalf("expected 0 network calls for Dropbox PDF, got %d", apiHits)
	}

	// Image with non-ASCII path should escape header and return thumbnail.
	imgResp := GetThumbnailInternal("test_dbx_thumb", "Foto/caffè.jpg", "", 256, true)
	if !imgResp.Success {
		t.Fatalf("expected Dropbox image success, got error: %s", imgResp.Error)
	}
	res := imgResp.Data.(ThumbnailResult)
	if res.Source != "dropbox" || res.MimeType != "image/jpeg" {
		t.Fatalf("unexpected Dropbox result: %+v", res)
	}
	if !strings.Contains(receivedArg, `\u00e8`) || !strings.Contains(receivedArg, "w256h256") {
		t.Fatalf("unexpected Dropbox-API-Arg header: %s", receivedArg)
	}
}

func TestGetThumbnail_Nextcloud_BasicAuthAndHtmlRejection(t *testing.T) {
	expectedThumb := sampleValidJPEG(72)
	var serveHTML bool

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		user, pass, ok := r.BasicAuth()
		if !ok || user != "alice" || pass != "s3cret" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		if r.Header.Get("OCS-APIRequest") != "true" {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if serveHTML {
			w.Header().Set("Content-Type", "text/html")
			_, _ = w.Write([]byte("<html>login page</html>"))
			return
		}
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write(expectedThumb)
	}))
	defer srv.Close()

	obscuredPass, err := obscure.Obscure("s3cret")
	if err != nil {
		t.Fatalf("obscure failed: %v", err)
	}

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_nc_thumb", map[string]string{
		"type":   "webdav",
		"vendor": "nextcloud",
		"url":    srv.URL + "/remote.php/dav/files/alice/",
		"user":   "alice",
		"pass":   obscuredPass,
	})
	defer mem.DeleteSection("test_nc_thumb")

	resp := GetThumbnailInternal("test_nc_thumb", "Docs/invoice.pdf", "", 256, false)
	if !resp.Success {
		t.Fatalf("expected Nextcloud success, got error: %s", resp.Error)
	}
	if resp.Data.(ThumbnailResult).Source != "nextcloud" {
		t.Fatalf("expected nextcloud source, got %+v", resp.Data)
	}

	// HTML error page with 200 OK must be rejected by magic-byte validation.
	serveHTML = true
	htmlResp := GetThumbnailInternal("test_nc_thumb", "Docs/invoice.pdf", "", 256, false)
	if !htmlResp.Success || htmlResp.Data.(ThumbnailResult).Source != "unsupported" {
		t.Fatalf("expected HTML response to be rejected as unsupported, got %+v", htmlResp)
	}
}

func TestGetThumbnail_EnforcesHard512KBCap(t *testing.T) {
	oversized := sampleValidJPEG(maxThumbnailResponseBytes + 1024)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "image/jpeg")
		_, _ = w.Write(oversized)
	}))
	defer srv.Close()

	prevURL := dropboxContentURL
	dropboxContentURL = srv.URL
	defer func() { dropboxContentURL = prevURL }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_cap_thumb", map[string]string{
		"type":  "dropbox",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_cap_thumb")

	resp := GetThumbnailInternal("test_cap_thumb", "huge.jpg", "", 256, true)
	if resp.Success {
		t.Fatal("expected payload exceeding 512 KB hard cap to be rejected")
	}
}

func TestGetThumbnail_CryptRemoteAlwaysSkipped(t *testing.T) {
	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_crypt_thumb", map[string]string{
		"type":   "crypt",
		"remote": "nonexistent:vault",
	})
	defer mem.DeleteSection("test_crypt_thumb")

	resp := GetThumbnailInternal("test_crypt_thumb", "secret.jpg", "id123", 256, true)
	if !resp.Success {
		t.Fatalf("expected crypt skip to return clean unsupported success, got error: %s", resp.Error)
	}
	res := resp.Data.(ThumbnailResult)
	if res.Source != "unsupported" || res.BytesBase64 != "" {
		t.Fatalf("expected empty unsupported result for crypt vault, got %+v", res)
	}
}

func TestFetchRangeExifOrSmallImageThumbnail_SmallExifAndLargePng(t *testing.T) {
	tmpDir := t.TempDir()
	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_range_local", map[string]string{
		"type": "local",
		"root": tmpDir,
	})
	defer mem.DeleteSection("test_range_local")

	// 1. Small PNG (<= 128 KB) -> small_image
	smallPng := sampleValidPNG()
	if err := os.WriteFile(filepath.Join(tmpDir, "small.png"), smallPng, 0600); err != nil {
		t.Fatal(err)
	}
	resp := fetchRangeExifOrSmallImageThumbnail(context.Background(), "test_range_local", "small.png")
	if !resp.Success || resp.Data.(ThumbnailResult).Source != "small_image" {
		t.Fatalf("expected small_image source, got %+v", resp)
	}

	// 2. Large JPEG (> 128 KB) with embedded EXIF thumbnail -> exif
	embeddedThumb := sampleValidJPEG(90)
	exifHead := buildTestJpegWithExifThumb(binary.LittleEndian, embeddedThumb)
	largeJpeg := make([]byte, maxSmallImageBytes+16384)
	copy(largeJpeg, exifHead)
	if err := os.WriteFile(filepath.Join(tmpDir, "camera.jpg"), largeJpeg, 0600); err != nil {
		t.Fatal(err)
	}
	exifResp := fetchRangeExifOrSmallImageThumbnail(context.Background(), "test_range_local", "camera.jpg")
	if !exifResp.Success || exifResp.Data.(ThumbnailResult).Source != "exif" {
		t.Fatalf("expected exif source for large camera JPEG, got %+v", exifResp)
	}
	decoded, err := base64.StdEncoding.DecodeString(exifResp.Data.(ThumbnailResult).BytesBase64)
	if err != nil || !bytes.Equal(decoded, embeddedThumb) {
		t.Fatalf("expected exact embedded EXIF thumbnail bytes (err=%v)", err)
	}

	// 3. Large PNG (> 128 KB) -> unsupported (zero full-size download)
	largePng := make([]byte, maxSmallImageBytes+4096)
	copy(largePng, smallPng)
	if err := os.WriteFile(filepath.Join(tmpDir, "huge.png"), largePng, 0600); err != nil {
		t.Fatal(err)
	}
	pngResp := fetchRangeExifOrSmallImageThumbnail(context.Background(), "test_range_local", "huge.png")
	if !pngResp.Success || pngResp.Data.(ThumbnailResult).Source != "unsupported" {
		t.Fatalf("expected large PNG to skip cleanly, got %+v", pngResp)
	}

	// 4. PDF on S3/SFTP -> unsupported (zero full-size download)
	if err := os.WriteFile(filepath.Join(tmpDir, "book.pdf"), []byte("%PDF-1.7"), 0600); err != nil {
		t.Fatal(err)
	}
	pdfResp := fetchRangeExifOrSmallImageThumbnail(context.Background(), "test_range_local", "book.pdf")
	if !pdfResp.Success || pdfResp.Data.(ThumbnailResult).Source != "unsupported" {
		t.Fatalf("expected PDF to skip cleanly on range fallback, got %+v", pdfResp)
	}
}

func TestExtractExifThumbnail_32BitOverflowOffsetsNoPanic(t *testing.T) {
	// Craft minimal JPEG APP1 Exif headers with extreme uint32 offsets (0x7FFFFFFF / 0xFFFFFFFF)
	// that would wrap negative under signed 32-bit int arithmetic on armeabi-v7a.
	for _, offset := range []uint32{0x7FFFFFFF, 0xFFFFFFFE, 0xFFFFFFFF} {
		var tiff bytes.Buffer
		tiff.WriteString("II")
		_ = binary.Write(&tiff, binary.LittleEndian, uint16(42))
		_ = binary.Write(&tiff, binary.LittleEndian, offset)
		tiff.Write(make([]byte, 32))

		var app1 bytes.Buffer
		app1.WriteString("Exif\x00\x00")
		app1.Write(tiff.Bytes())

		var jpeg bytes.Buffer
		jpeg.Write([]byte{0xFF, 0xD8, 0xFF, 0xE1})
		_ = binary.Write(&jpeg, binary.BigEndian, uint16(app1.Len()+2))
		jpeg.Write(app1.Bytes())

		if got, ok := extractExifJpegThumbnail(jpeg.Bytes()); ok || got != nil {
			t.Fatalf("expected crafted offset 0x%x to fail safely, got ok=%v len=%d", offset, ok, len(got))
		}
	}
}

func TestValidateGoogleThumbnailURL_HostAndSchemeChecks(t *testing.T) {
	if _, ok := validateGoogleThumbnailURL("https://lh3.googleusercontent.com/abc=s256"); !ok {
		t.Fatal("expected https lh3.googleusercontent.com to be trusted")
	}
	if !isGoogleUserContentHost("lh3.googleusercontent.com:443") {
		t.Fatal("expected lh3.googleusercontent.com to be detected as googleusercontent CDN")
	}
	if _, ok := validateGoogleThumbnailURL("http://lh3.googleusercontent.com/abc=s256"); ok {
		t.Fatal("expected plaintext http googleusercontent URL to be rejected")
	}
	if _, ok := validateGoogleThumbnailURL("https://evil.example.com/thumb=s256"); ok {
		t.Fatal("expected untrusted non-Google host to be rejected")
	}
	if _, ok := validateGoogleThumbnailURL("file:///etc/passwd"); ok {
		t.Fatal("expected file:// scheme to be rejected")
	}
}

func TestBuildNextcloudPreviewURL_StripsEmbeddedUserInfo(t *testing.T) {
	rawURL := "https://" + "alice" + ":" + "s3cr3t" + "@cloud.example.com/remote.php/dav/files/alice/Docs"
	got, ok := buildNextcloudPreviewURL(rawURL, "photo.jpg", 256)
	if !ok {
		t.Fatal("expected Nextcloud preview URL to build")
	}
	if strings.Contains(got, "alice") || strings.Contains(got, "s3cr3t") {
		t.Fatalf("expected embedded URL userinfo to be stripped, got: %s", got)
	}
}

func TestOAuthClientCache_ReusesAndInvalidatesOnConfigChange(t *testing.T) {
	mem := ensureMemStorageInstalled()
	const remote = "test_oauth_cache_drv"
	mem.ReplaceSection(remote, map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection(remote)

	c1, err := buildOAuthRemoteClient(context.Background(), remote, mem, "drive", 5*time.Second)
	if err != nil {
		t.Fatalf("first buildOAuthRemoteClient failed: %v", err)
	}
	c2, err := buildOAuthRemoteClient(context.Background(), remote, mem, "drive", 15*time.Second)
	if err != nil {
		t.Fatalf("second buildOAuthRemoteClient failed: %v", err)
	}
	if c1.Transport != c2.Transport {
		t.Fatal("expected cached OAuth RoundTripper to be reused across calls")
	}
	if c1.Timeout != 5*time.Second || c2.Timeout != 15*time.Second {
		t.Fatalf("expected independent per-caller timeouts, got %v and %v", c1.Timeout, c2.Timeout)
	}

	// Mutating remote config must invalidate the cached transport.
	mem.ReplaceSection(remote, map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	c3, err := buildOAuthRemoteClient(context.Background(), remote, mem, "drive", 5*time.Second)
	if err != nil {
		t.Fatalf("third buildOAuthRemoteClient failed: %v", err)
	}
	if c3.Transport == c1.Transport {
		t.Fatal("expected ReplaceSection to invalidate cached OAuth RoundTripper")
	}
}

func TestGetThumbnail_QuickPeekHDPreview_AllProvidersAndLimits(t *testing.T) {
	// 1. Verify clamping & response limit tiers.
	if got := clampThumbnailSize(2400); got != 1600 {
		t.Fatalf("expected maxSize=2400 to clamp to 1600, got %d", got)
	}
	if got := thumbnailResponseLimitForSize(256); got != maxThumbnailResponseBytes {
		t.Fatalf("expected 512 KB cap for maxSize=256, got %d", got)
	}
	if got := thumbnailResponseLimitForSize(1600); got != maxQuickPeekResponseBytes {
		t.Fatalf("expected 2 MB cap for maxSize=1600, got %d", got)
	}
	if got := dropboxSizeTag(1024); got != "w1024h768" {
		t.Fatalf("expected w1024h768 for 1024, got %s", got)
	}
	if got := dropboxSizeTag(1600); got != "w2048h1536" {
		t.Fatalf("expected w2048h1536 for 1600, got %s", got)
	}

	// 2. Google Drive =s1600 + allows >512 KB (<= 2 MB) payload.
	hdPayload := sampleValidJPEG(700 * 1024) // 700 KB: exceeds 512 KB thumb cap, within 2 MB HD cap
	var gotDrivePath string
	driveSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/drive/v3/files/hdfile1"):
			_ = json.NewEncoder(w).Encode(map[string]interface{}{
				"hasThumbnail":  true,
				"thumbnailLink": "http://" + r.Host + "/cdn/photo=s220",
			})
		case strings.HasPrefix(r.URL.Path, "/cdn/photo"):
			gotDrivePath = r.URL.Path
			w.Header().Set("Content-Type", "image/jpeg")
			_, _ = w.Write(hdPayload)
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer driveSrv.Close()

	prevDrive := driveAPIBaseURL
	driveAPIBaseURL = driveSrv.URL
	defer func() { driveAPIBaseURL = prevDrive }()

	mem := ensureMemStorageInstalled()
	mem.ReplaceSection("test_gdrive_hd", map[string]string{
		"type":  "drive",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_gdrive_hd")

	driveResp := GetThumbnailInternal("test_gdrive_hd", "Photos/sunset.heic", "hdfile1", 1600, false)
	if !driveResp.Success {
		t.Fatalf("expected Drive HD preview success, got error: %s", driveResp.Error)
	}
	if gotDrivePath != "/cdn/photo=s1600" {
		t.Fatalf("expected =s1600 resize for HD preview, got %q", gotDrivePath)
	}
	decodedDrive, err := base64.StdEncoding.DecodeString(driveResp.Data.(ThumbnailResult).BytesBase64)
	if err != nil || len(decodedDrive) != len(hdPayload) {
		t.Fatalf("expected 700 KB HD preview bytes, got len=%d err=%v", len(decodedDrive), err)
	}

	// 3. OneDrive c1600x1600 -> large fallback chain.
	var odRequestedPaths []string
	odSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		odRequestedPaths = append(odRequestedPaths, r.URL.Path)
		if strings.Contains(r.URL.Path, "/thumbnails/0/c1600x1600/content") {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if strings.Contains(r.URL.Path, "/thumbnails/0/large/content") {
			w.Header().Set("Content-Type", "image/jpeg")
			_, _ = w.Write(hdPayload)
			return
		}
		w.WriteHeader(http.StatusNotFound)
	}))
	defer odSrv.Close()

	prevOD := oneDriveGraphBase["global"]
	oneDriveGraphBase["global"] = odSrv.URL
	defer func() { oneDriveGraphBase["global"] = prevOD }()

	mem.ReplaceSection("test_od_hd", map[string]string{
		"type":     "onedrive",
		"drive_id": "drv_hd",
		"token":    validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_od_hd")

	odResp := GetThumbnailInternal("test_od_hd", "Photos/pic.jpg", "itm_hd", 1600, false)
	if !odResp.Success {
		t.Fatalf("expected OneDrive HD preview success, got error: %s", odResp.Error)
	}
	if len(odRequestedPaths) != 2 ||
		!strings.HasSuffix(odRequestedPaths[0], "/thumbnails/0/c1600x1600/content") ||
		!strings.HasSuffix(odRequestedPaths[1], "/thumbnails/0/large/content") {
		t.Fatalf("expected c1600x1600 -> large fallback sequence, got %v", odRequestedPaths)
	}

	// 4. Dropbox w2048h1536 + enforces hard 2 MB cap on HD requests.
	var dbxArg string
	serveTooBig := false
	dbxSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		dbxArg = r.Header.Get("Dropbox-API-Arg")
		w.Header().Set("Content-Type", "image/jpeg")
		if serveTooBig {
			_, _ = w.Write(sampleValidJPEG(maxQuickPeekResponseBytes + 1024))
			return
		}
		_, _ = w.Write(hdPayload)
	}))
	defer dbxSrv.Close()

	prevDbx := dropboxContentURL
	dropboxContentURL = dbxSrv.URL
	defer func() { dropboxContentURL = prevDbx }()

	mem.ReplaceSection("test_dbx_hd", map[string]string{
		"type":  "dropbox",
		"token": validTestOAuthTokenJSON(),
	})
	defer mem.DeleteSection("test_dbx_hd")

	dbxResp := GetThumbnailInternal("test_dbx_hd", "Photos/iphone.heic", "", 1600, false)
	if !dbxResp.Success {
		t.Fatalf("expected Dropbox HD preview success, got error: %s", dbxResp.Error)
	}
	if !strings.Contains(dbxArg, "w2048h1536") {
		t.Fatalf("expected w2048h1536 tag in Dropbox-API-Arg, got %s", dbxArg)
	}

	serveTooBig = true
	overCapResp := GetThumbnailInternal("test_dbx_hd", "Photos/huge.jpg", "", 1600, false)
	if overCapResp.Success {
		t.Fatal("expected HD preview exceeding 2 MB cap to be rejected")
	}
}



