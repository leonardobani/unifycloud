# Security, Privacy & App Lock 🛡️

Security and data privacy are the foundational design principles of UnifyCloud. This document explains how your credentials, tokens, media streams, decrypted vault previews, bug diagnostics, and files are protected across every supported operating system.

---

## 🔒 Zero-Plaintext In-RAM Architecture

Many CLI-based cloud managers write an unencrypted configuration file (such as `rclone.conf`, `.credentials`, or plain `.json` tokens) directly to your home directory or app sandbox. On shared laptops, compromised endpoints, or unencrypted backups, those plaintext files can expose every connected cloud account at once.

**UnifyCloud uses a zero-plaintext in-memory storage model**:

```mermaid
flowchart TD
    subgraph Storage["Persistent Encrypted Storage"]
        A["OS Hardware-Backed Vault<br>Android Keystore / Apple Keychain / Linux Secret Service / Windows DPAPI"]
    end

    subgraph AppStartup["Application Startup"]
        B["Flutter / SecureConfigService<br>TokenUtils Sanitization & RAM-Only Decryption"]
    end

    subgraph Engine["Native Go Engine (CGO)"]
        C["MemoryStorage<br>In-RAM Config Store (Zero Disk Writes)"]
        D["Active Cloud Sessions<br>Path-Traversal, SSRF & Redirect Guarded Operations"]
    end

    A -->|"AES-256 Decryption"| B
    B -->|"Injected via C-FFI Memory"| C
    C --> D
```

1. **OS-Encrypted Persistence**: All cloud configurations, OAuth refresh tokens, passwords, and Crypt passphrases are stored encrypted using your platform's native cryptographic vault via `flutter_secure_storage`.
2. **Startup Token Sanitization & RAM-Only Injection**: At startup, `TokenUtils.sanitizeIniConfig()` repairs any legacy or malformed token formatting, and the decrypted config is injected across Dart C-FFI directly into a custom `MemoryStorage` backend inside the Go engine.
3. **Zero Plaintext Config on Disk**: The Go engine never writes `rclone.conf` to disk. Credentials live strictly in volatile RAM during the session and are cleared on exit or remote disconnection.
4. **Hardened OAuth2 Loopback Sign-In**: OAuth2 flows enforce **PKCE S256**, cryptographically random `state` validation, and ephemeral `127.0.0.1` loopback binding.
5. **Complete Wipe (`Clear All Credentials`)**: Triggering **Settings ➔ Security & Encryption ➔ Clear All Credentials** wipes the encrypted OS storage, clears Go's in-RAM config, stops all active Video QuickPeek media streams, clears pending cloud links, purges the RAM directory cache, clears pinned favorites, clears active search results & custom search drive overrides, clears the local cloud-doc registry, resets both Explorer panes, purges RAM thumbnail & Flutter image caches, and deletes **all** regular and Crypt vault preview caches from disk.

---

## 🔑 Operating System Keychain Integrations

UnifyCloud integrates directly with the official security framework of each platform:

| Platform | Underlying Security Service | Encryption Standard |
|---|---|---|
| **Android** | Android Keystore Provider & EncryptedSharedPreferences | AES-256 GCM (Hardware-backed on supported devices) |
| **Linux** | FreeDesktop Secret Service API (`libsecret`, GNOME Keyring, KWallet) | AES-256 (Protected by user login keyring) |
| **macOS** | Apple Keychain Services | AES-256 (Protected by Secure Enclave / login keychain) |
| **iOS** | iOS Keychain | Hardware-backed Secure Enclave (`kSecAttrAccessibleWhenUnlocked`) |
| **Windows** | Windows Data Protection API (DPAPI) | AES / Triple-DES tied to user Windows credentials |

---

## 🔐 App Lock: 6-Digit PIN, Biometrics & Hardening

Protect your connected cloud accounts and local disks against unauthorized physical access with UnifyCloud's built-in **App Lock Gate**:

```
+-------------------------------------------------------------+
|                                                             |
|                          [ LOCK ICON ]                      |
|                                                             |
|                           UnifyCloud                        |
|                     Enter your 6-digit PIN                  |
|                                                             |
|                        [ * * * * * * ]                      |
|                                                             |
|                        [ 1 ] [ 2 ] [ 3 ]                    |
|                        [ 4 ] [ 5 ] [ 6 ]                    |
|                        [ 7 ] [ 8 ] [ 9 ]                    |
|                        [BIO] [ 0 ] [DEL]                    |
|                                                             |
|                   [ Unlock with Biometrics ]                |
|                                                             |
+-------------------------------------------------------------+
```

### Security Controls:
- **Salted PBKDF2-HMAC-SHA256 PIN Hashing**: Your 6-digit PIN is never stored in plaintext. `AppLockService` derives a 32-byte key in a background isolate using **PBKDF2-HMAC-SHA256** (`100,000` iterations with a cryptographically random 16-byte salt) and performs **constant-time comparison** during verification. Desktop keyboard entry is supported with automatic submission on the 6th digit.
- **Persisted Brute-Force Lockout Backoff**: After **5 failed PIN attempts**, App Lock enforces an exponential cooldown (`30s` ➔ `60s` ➔ `120s` ➔ `240s` ➔ `480s` ➔ up to `15 minutes` / `900s`). Lockout counters and timestamps are persisted inside encrypted secure storage so restarting or force-closing the app cannot bypass rate limiting.
- **Biometric Authentication**: Unlock using Fingerprint, Touch ID, or Face Recognition via Android `BiometricPrompt` and Apple `LocalAuthentication` (`biometricOnly: true`).
- **Background & Foreground Inactivity Auto-Lock**: Configure when UnifyCloud automatically re-locks:
  - **Immediately** *(locks the instant you switch apps or minimize)*
  - **After 1 minute**
  - **After 5 minutes**
  - **After 15 minutes**
  - **After 30 minutes**
  *(Timed options trigger both after backgrounding AND after foreground inactivity while idle.)*
- **Android `FLAG_SECURE` Privacy Shield**: While App Lock is engaged on Android, UnifyCloud enables `WindowManager.LayoutParams.FLAG_SECURE` to block screenshots and prevent sensitive screens from appearing in the Android Recents task switcher.
- **Full Gate, Link & Notification Protection**: While locked, `AppLockGate` covers all routes (`PopScope` blocks back dismissal), tapping OS notifications or receiving deep links cannot navigate or expose files until unlocked, and ephemeral **Crypt vault previews are immediately wiped from disk**.

### Setting Up App Lock:
1. Open **Settings** ➔ **Security & Encryption**.
2. Toggle ON **App Lock (PIN / Biometrics)**.
3. Enter and confirm your 6-digit PIN.
4. *(Optional)* Toggle ON **Biometric Authentication**.
5. Select your preferred **Auto Lock** timeout.
6. Use **Change PIN** anytime (verifies your current PIN first), or toggle App Lock OFF after verifying your current PIN.

---

## 🛡️ Client-Side AES-256 Crypt Vaults & Isolated Previews

When storing files on third-party clouds (Google Drive, OneDrive, Dropbox), your data can be scanned, indexed, or exposed in provider breaches. UnifyCloud embeds Rclone's battle-tested **Crypt** backend so files are encrypted on your device before upload:

### Cryptographic Standards:
- **Authenticated Content Encryption**: **AES-256-CTR** (Counter Mode) combined with **Poly1305** message authentication (MAC) to detect tampering.
- **Filename & Directory Name Encryption**:
  - `standard` *(Recommended)*: AES-256 filename encryption with base32hex encoding; hides extensions and directory names when enabled.
  - `obfuscate`: Lightweight reversible substitution cipher.
  - `off`: Encrypts file contents only while preserving filenames.
- **Scrypt Key Derivation**: Your master password and optional salt pass through **Scrypt** key derivation to resist offline brute-force attacks.
- **100% Standard Rclone Crypt Portability**: Vaults created in UnifyCloud are fully compatible with official Rclone CLI on any platform:
  ```bash
  rclone mount myremote:EncryptedVault /mnt/vault --crypt-password="your-password"
  ```

### Zero-Leak Crypt Vault Preview & Thumbnail Isolation:
Opening a remote file or viewing thumbnails requires careful cache handling so plaintext decrypted vault data never leaks onto persistent caches:
- **Regular Cloud Previews**: Cached in `unifycloud_previews` and automatically pruned according to your **Settings ➔ Storage, Downloads & Cache ➔ Preview Cache Policy** (**Cache size** LRU `25–10240 MB` or **Time period** TTL `1–720 hours`, plus manual **Clear cache**).
- **Crypt Vault Previews**: Always isolated inside a dedicated ephemeral temp folder (`unifycloud_vault_previews`) restricted with POSIX `0700` owner-only permissions—and Crypt thumbnails are strictly isolated from regular disk thumbnail caches. Vault previews are **automatically wiped**:
  1. Immediately whenever **App Lock** locks the app.
  2. On **clean app exit** (including Desktop Tray **Quit**).
  3. On **next app startup** (automatic recovery in case of a power loss or sudden crash).
  4. Whenever you run **Clear All Credentials**.

> [!CAUTION]
> Always keep an offline backup of your **Crypt Master Password** and **Salt**. Without them, neither UnifyCloud nor your cloud provider can decrypt your files.

---

## 🧱 Network, Streaming & Memory Hardening

UnifyCloud undergoes dedicated security and memory audits across both the native Go engine and platform integrations:

- **SSRF, Redirect & Credential Leak Guards**: Hardens OneDrive `@odata.nextLink` pagination URLs and Google Drive thumbnail URLs/redirects against SSRF, cross-origin Bearer token leaks, and HTTPS downgrades; strips embedded userinfo from Nextcloud URLs; validates remote names, `..` path traversal segments, and Trash entry IDs.
- **Hardened Loopback Range Streaming (Video QuickPeek)**: Local video streaming servers bind strictly to loopback (`127.0.0.1`) with per-session unguessable tokens, bounded lifetimes, and clean teardown on viewer close or credential wipe.
- **Bounded Thumbnail & Memory Safety**: Enforces a hard 512 KB cap on remote thumbnail fetches, guards against 32-bit EXIF TIFF offset overflows during 64 KB range reads, isolates Linux temp rendering inside private `0700` directories with timeout cleanup, bounds FFI worker pools and shared-folder LRU+TTL caches, and uses refcounted native Linux portal states (`GCancellable`) to prevent use-after-free bugs.

---

## 🐞 Privacy-First GitLab Bug Reporting & Feedback

UnifyCloud collects **zero analytics and zero telemetry**.

### Automatic Secret Redaction on Bug Reports:
When an unexpected error occurs, UnifyCloud offers an optional **Report Issue** button that protects your privacy before anything leaves your device:
1. **Automatic Secret & PII Redaction**: `BugReportService.sanitizeDiagnostics()` strips:
   - OAuth `access_token`, `refresh_token`, `id_token`, `client_secret`, and authorization codes
   - Passwords, Crypt passphrases, `password2` / salts, S3 access/secret keys, private keys, and cookies
   - HTTP `Bearer` and `Basic` authorization headers
   - Credentials embedded inside URLs (`https://user:pass@...`) or query parameters
   - Local OS usernames in Unix (`/home/[USER]`, `/Users/[USER]`) and Windows (`C:\Users\[USER]`) file paths
2. **Mandatory Preview Before Opening GitLab**: You always inspect the exact redacted diagnostics inside a preview dialog (with a **Copy Error** option) and explicitly click **Open GitLab Issue**—nothing is ever transmitted automatically.

### No-Account Email Feedback (GitLab Service Desk):
Under **Settings ➔ About UnifyCloud ➔ Feedback & Help**, you can send feature ideas, support requests, or bug reports directly via your own email app—automatically creating a GitLab Service Desk ticket without needing a GitLab account. Including non-personal app version, build channel, and OS metadata is opt-in via a toggle.
