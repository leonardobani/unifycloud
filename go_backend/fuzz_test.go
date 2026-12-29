package main

import (
	"os"
	"path/filepath"
	"testing"
)

func FuzzExtractExifJpegThumbnail(f *testing.F) {
	// Seed with minimal JPEG SOI/EOI, truncated APP1 Exif, and empty payloads.
	f.Add([]byte{})
	f.Add([]byte{0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x08, 'E', 'x', 'i', 'f', 0x00, 0x00})
	f.Add([]byte{0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x1A, 'E', 'x', 'i', 'f', 0x00, 0x00, 'I', 'I', 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xD9})
	f.Add([]byte{0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x1A, 'E', 'x', 'i', 'f', 0x00, 0x00, 'M', 'M', 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF})
	f.Add([]byte{0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A})

	f.Fuzz(func(t *testing.T, data []byte) {
		if len(data) > 128*1024 {
			return
		}
		thumb, ok := extractExifJpegThumbnail(data)
		if ok {
			if len(thumb) < 4 || thumb[0] != 0xFF || thumb[1] != 0xD8 {
				t.Fatalf("extractExifJpegThumbnail returned invalid JPEG header: len=%d", len(thumb))
			}
		}
	})
}

func FuzzMemoryStorageIniRoundTrip(f *testing.F) {
	f.Add("[drive1]\ntype = drive\ntoken = {\"access_token\":\"abc\"}\n")
	f.Add("[local]\ntype = local\nroot = /tmp\n[crypt]\ntype = crypt\nremote = drive1:sec\n")
	f.Add("")
	f.Add(";;; comment\n=noname\n[bad\nkey=val=with=eq\n")
	f.Add("[sec]\nk1 = v1\n\n[sec2]\nk2 = v2\r\n")

	f.Fuzz(func(t *testing.T, content string) {
		if len(content) > 64*1024 {
			return
		}
		mem := newMemoryStorage()
		if err := mem.LoadFromIni(content); err != nil {
			return
		}
		_ = mem.GetSectionList()
		mem.SetValueIfSectionExists("__missing__", "k", "v")
		if mem.HasSection("__missing__") {
			t.Fatalf("SetValueIfSectionExists created missing section")
		}
		mem.SetValue("fuzz_sec", "fuzz_key", "fuzz_val")
		if v, ok := mem.GetValue("fuzz_sec", "fuzz_key"); !ok || v != "fuzz_val" {
			t.Fatalf("GetValue mismatch after SetValue: ok=%v v=%q", ok, v)
		}
		mem.DeleteSection("fuzz_sec")
		_, _ = mem.Serialize()
	})
}

func FuzzParseCloudLinks(f *testing.F) {
	f.Add("https://drive.google.com/file/d/1AbCdEfGhIjKlMnOp/view?usp=sharing&resourcekey=0-abcd1234")
	f.Add("https://onedrive.live.com/?cid=123456&id=123456!789")
	f.Add("https://www.dropbox.com/s/abcdef/file.pdf?dl=0")
	f.Add("https://cloud.example.com/s/xyz123")
	f.Add("javascript:alert(1)")
	f.Add("http://127.0.0.1:8080/../../etc/passwd")
	f.Add("")

	// Ensure fuzzing never touches live network accounts by using an empty MemoryStorage.
	f.Fuzz(func(t *testing.T, rawURL string) {
		if len(rawURL) > 8*1024 {
			return
		}
		memStorageMu.Lock()
		prev := currentMemStorage
		empty := newMemoryStorage()
		currentMemStorage = empty
		memStorageMu.Unlock()
		defer func() {
			memStorageMu.Lock()
			currentMemStorage = prev
			memStorageMu.Unlock()
		}()

		_ = ResolveCloudLinkInternal(rawURL, "")
		_ = safeSharedFileName(rawURL)
		_ = isValidCloudResourceID(rawURL)
		_ = isValidHeaderToken(rawURL)
		_, _ = normalizeSecureAPIBaseURL(rawURL)
	})
}

func FuzzParseTrashInfo(f *testing.F) {
	f.Add([]byte("[Trash Info]\nPath=/tmp/hello%20world.txt\nDeletionDate=2026-01-02T03:04:05\n"))
	f.Add([]byte("[Trash Info]\nPath=/tmp/trailing%20 \nDeletionDate=2026-12-29T20:00:00\r\n"))
	f.Add([]byte("[Trash Info]\nPath=../../etc/passwd\nDeletionDate=bad\n"))
	f.Add([]byte("[Trash Info]\nPath=/tmp/null%00byte\n"))
	f.Add([]byte{})

	tmpDir := f.TempDir()
	f.Fuzz(func(t *testing.T, raw []byte) {
		if len(raw) > 32*1024 {
			return
		}
		infoPath := filepath.Join(tmpDir, "item.trashinfo")
		if err := os.WriteFile(infoPath, raw, 0600); err != nil {
			t.Skip()
		}
		_, _, _ = parseTrashInfoFile(raw)
		_ = safeSharedFileName(string(raw))
	})
}
