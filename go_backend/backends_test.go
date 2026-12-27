package main

import (
	"encoding/json"
	"testing"

	"github.com/rclone/rclone/fs/config/obscure"
)

func TestListSupportedBackendsInternal(t *testing.T) {
	resp := ListSupportedBackendsInternal()
	if !resp.Success {
		t.Fatalf("ListSupportedBackendsInternal failed: %s", resp.Error)
	}

	raw, err := json.Marshal(resp.Data)
	if err != nil {
		t.Fatalf("failed to marshal response data: %v", err)
	}
	var backends []BackendInfo
	if err := json.Unmarshal(raw, &backends); err != nil {
		t.Fatalf("failed to unmarshal backends: %v", err)
	}

	if len(backends) < 50 {
		t.Fatalf("expected at least 50 compiled rclone backends, got %d", len(backends))
	}

	byName := make(map[string]BackendInfo, len(backends))
	for _, b := range backends {
		byName[b.Name] = b
	}

	required := []string{
		"mega", "protondrive", "pcloud", "box", "filen", "koofr", "b2",
		"ftp", "smb", "yandex", "google photos", "google cloud storage", "azureblob", "storj",
		"seafile", "drive", "dropbox", "onedrive", "webdav", "sftp", "s3",
		"local", "crypt", "union", "alias",
	}
	for _, name := range required {
		if _, ok := byName[name]; !ok {
			t.Errorf("expected backend %q in ListSupportedBackendsInternal()", name)
		}
	}

	// Verify MEGA option metadata exposes user + password as required and pass as IsPassword
	mega := byName["mega"]
	var foundUser, foundPass bool
	for _, opt := range mega.Options {
		if opt.Name == "user" {
			foundUser = true
			if !opt.Required {
				t.Errorf("expected mega.user to have required=true")
			}
		}
		if opt.Name == "pass" {
			foundPass = true
			if !opt.Required || !opt.IsPassword {
				t.Errorf("expected mega.pass to have required=true and is_password=true (got req=%v pw=%v)", opt.Required, opt.IsPassword)
			}
		}
	}
	if !foundUser || !foundPass {
		t.Fatalf("expected mega backend to expose user and pass options (user=%v, pass=%v)", foundUser, foundPass)
	}
}

func TestSetRemoteConfigInternalAutoObscuresPasswords(t *testing.T) {
	ensureMemStorageInstalled()
	mem := getMemStorage()

	cases := []struct {
		remoteName string
		remoteType string
		options    map[string]string
		secretKeys []string
	}{
		{
			remoteName: "test_mega_obs",
			remoteType: "mega",
			options:    map[string]string{"user": "u@example.com", "pass": "SuperSecretMega!"},
			secretKeys: []string{"pass"},
		},
		{
			remoteName: "test_proton_obs",
			remoteType: "protondrive",
			options: map[string]string{
				"username":         "user@proton.me",
				"password":         "ProtonLoginPass!",
				"mailbox_password": "ProtonMailboxPass!",
			},
			secretKeys: []string{"password", "mailbox_password"},
		},
		{
			remoteName: "test_filen_obs",
			remoteType: "filen",
			options: map[string]string{
				"email":    "f@example.com",
				"password": "FilenPassword!",
				"api_key":  "filen_api_key_12345",
			},
			secretKeys: []string{"password", "api_key"},
		},
		{
			remoteName: "test_ftp_obs",
			remoteType: "ftp",
			options:    map[string]string{"host": "ftp.example.com", "user": "alice", "pass": "FtpPass123!"},
			secretKeys: []string{"pass"},
		},
		{
			remoteName: "test_smb_obs",
			remoteType: "smb",
			options:    map[string]string{"host": "nas.local", "user": "bob", "pass": "SmbPass123!"},
			secretKeys: []string{"pass"},
		},
		{
			remoteName: "test_crypt_obs",
			remoteType: "crypt",
			options:    map[string]string{"remote": "local:/tmp", "password": "CryptPass!", "password2": "CryptSalt!"},
			secretKeys: []string{"password", "password2"},
		},
	}

	for _, tc := range cases {
		t.Run(tc.remoteType, func(t *testing.T) {
			t.Cleanup(func() { mem.DeleteSection(tc.remoteName) })

			optsJSON, err := json.Marshal(tc.options)
			if err != nil {
				t.Fatalf("marshal failed: %v", err)
			}
			resp := SetRemoteConfigInternal(tc.remoteName, tc.remoteType, string(optsJSON))
			if !resp.Success {
				t.Fatalf("SetRemoteConfigInternal(%s) failed: %s", tc.remoteType, resp.Error)
			}

			for _, key := range tc.secretKeys {
				stored, ok := mem.GetValue(tc.remoteName, key)
				if !ok || stored == "" {
					t.Fatalf("expected %s.%s to be stored", tc.remoteType, key)
				}
				if stored == tc.options[key] {
					t.Fatalf("expected %s.%s to be obscured, got plaintext", tc.remoteType, key)
				}
				revealed, revErr := obscure.Reveal(stored)
				if revErr != nil {
					t.Fatalf("expected %s.%s to be valid obscured string: %v", tc.remoteType, key, revErr)
				}
				if revealed != tc.options[key] {
					t.Fatalf("revealed %s.%s = %q, want %q", tc.remoteType, key, revealed, tc.options[key])
				}

				// Passing already-obscured value again must NOT double-obscure
				reOpts := map[string]string{}
				for k, v := range tc.options {
					reOpts[k] = v
				}
				reOpts[key] = stored
				reJSON, _ := json.Marshal(reOpts)
				resp2 := SetRemoteConfigInternal(tc.remoteName, tc.remoteType, string(reJSON))
				if !resp2.Success {
					t.Fatalf("second SetRemoteConfigInternal(%s) failed: %s", tc.remoteType, resp2.Error)
				}
				stored2, _ := mem.GetValue(tc.remoteName, key)
				if stored2 != stored {
					t.Fatalf("expected %s.%s not to be double-obscured: got %q, want %q", tc.remoteType, key, stored2, stored)
				}
			}
		})
	}
}
