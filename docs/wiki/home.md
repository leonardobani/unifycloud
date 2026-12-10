# Welcome to the UnifyCloud Wiki ☁️

> **Latest Release:** **v2.1.0** — [View Releases & Downloads](https://gitlab.com/unifycloud-app/unifycloud/-/releases)

**UnifyCloud** is a free and open-source (GPL-3.0), cross-platform multi-cloud storage manager and automated synchronization suite. Built with **Flutter (Material 3)** and powered by an embedded native **Go (Rclone)** engine via high-performance **Dart C-FFI**, UnifyCloud unifies your scattered cloud accounts, encrypted vaults, and local/external device disks into one fast, privacy-first application.

---

## 🌟 Key Capabilities at a Glance

| Feature | Description |
|---|---|
| **Multi-Cloud & Device Disk Aggregation** | Connect Google Drive, Microsoft OneDrive, Dropbox, Nextcloud/WebDAV, SFTP, Amazon S3, and Local Storage alongside auto-discovered **Device Disks** (Internal storage, USB drives, SD cards, SSDs, and HDDs). |
| **Global Cross-Cloud & Cross-Drive Search** | Search simultaneously across all connected clouds, E2EE Crypt vaults, and local/external disks with glob wildcards (`*.pdf`), multi-drive scoping, file-type presets or custom extensions, size ranges, folder depth limits, and live streaming results. |
| **Direct Cloud-to-Cloud & Drive-to-Drive Transfers** | Copy or move files directly between any two clouds—or between a USB/SD card and an encrypted cloud vault—streaming in memory chunks without temporary local disk copies. |
| **Every Backup & Sync Strategy** | Configure **Local → Remote** (Incremental Backup `copy` or Mirror `sync`), **Remote → Local** (reverse pull or reverse mirror), or true **Two-Way Mirror (`bisync`)** with conflict preservation, targeting any cloud, Crypt vault, or external Device Disk, including **Daily at a set time** scheduling. |
| **Instant Browsing (Warm Cache & Prefetching)** | RAM-only LRU directory cache with Stale-While-Revalidate, a warm Go Rclone Fs cache, a priority 3-worker FFI pool, and configurable speculative subfolder & desktop hover prefetching (`Off`, `Balanced`, `Aggressive`). |
| **Dual-Pane Commander Mode** | Side-by-side file managers on Desktop, Foldables, and Tablets with cross-pane and subfolder drag-and-drop, F5–F8 Commander actions, multi-selection batch operations, and customizable touch long-press gestures. |
| **Real-Time Storage Monitor & Pinned Favorites** | Track combined aggregate cloud capacity, per-drive usage, and mounted Device Disk free space in real time, and pin frequently used files or folders to the **Home** screen for one-tap access. |
| **End-to-End Encryption (Crypt Vaults)** | Protect sensitive files with client-side **AES-256-CTR + Poly1305** encryption (contents, filenames, directory names) on top of any cloud with a one-click **Create Vault Here** shortcut—100% compatible with standard Rclone Crypt. |
| **Zero-Plaintext In-RAM Security & Hardened App Lock** | Credentials live encrypted in the OS Keystore/Keychain and decrypt only into Go RAM (never plaintext on disk). Protected by a 6-digit PIN (salted PBKDF2-HMAC-SHA256) + Biometrics, persisted brute-force lockout backoff, foreground/background auto-lock, Android `FLAG_SECURE`, and isolated `0700` Crypt vault previews wiped on lock or exit. |
| **Preview Cache Policy** | Control local disk usage for opened remote files via automatic **Cache size** (LRU) or **Time period** (TTL) eviction policies, plus one-tap cache clearing. |
| **Native Background, Tray & Notifications** | Android Foreground Service and persistent cross-platform notifications (Transfers, Sync & Backup, Auth-Expired, and privacy-redacted GitLab Bug Reporting); Desktop System Tray with live transfer **and** sync status, `--background` / `--minimized` flags, and Linux XDG Autostart. |
| **Themes, Custom Sidebar & 6 Languages** | Choose from **4 Material 3 palettes** (*UnifyCloud Logo*, *COSMIC DE*, *Follow Phone / Material You*, *Classic Blue*) in Light/Dark/System mode, customize desktop sidebar quick shortcuts, and switch between **6 languages** (English, Italian, French, Polish, Spanish, Arabic) or System default. |

---

## 🏗️ System Architecture

UnifyCloud combines Material 3 UI rendering in Flutter with an embedded native Go/Rclone storage, search, and synchronization engine:

```mermaid
flowchart TD
    subgraph UI["Flutter Frontend (Dart 3.14+ / Flutter 3.50+)"]
        A["Material 3 Responsive UI<br>4 Themes / Collapsible Sidebar / Dual-Pane"]
        B["State Management<br>Riverpod 3 Notifiers (Accounts, Mounts, Search, Sync, Transfers)"]
        C["Declarative Routing & Security Gate<br>GoRouter + Hardened AppLockGate"]
        D["Platform Services<br>Foreground Service / System Tray / Notifications / Autostart"]
    end

    subgraph FFI["Dart C-FFI Bridge & Smart Caching"]
        E["Generated C Bindings<br>ffigen + Priority 3-Worker Isolate Pool"]
        F["Service Layer<br>RcloneService / OAuthService / DeviceMounts / FileOpener / BugReport"]
        G["RAM LRU Directory Cache<br>Stale-While-Revalidate + Speculative Prefetcher"]
    end

    subgraph Core["Native Embedded Go Engine (CGO)"]
        H["librclone_wrapper<br>C-Shared Dynamic Library + Warm Fs Cache"]
        I["In-Memory Config Storage<br>Zero Plaintext on Disk"]
        J["Async Engines<br>Transfers / Copy-Sync-Bisync / Incremental Global Search"]
        K["Rclone Backends Core<br>Drive, OneDrive, Dropbox, S3, WebDAV, SFTP, Crypt, Local"]
    end

    subgraph Providers["Cloud & Device Storage"]
        L["Google Drive / OneDrive / Dropbox"]
        M["Nextcloud / WebDAV / SSH SFTP"]
        N["Amazon S3 / MinIO / Wasabi / R2 / B2"]
        O["Auto-Discovered Device Disks (Internal, USB, SD, SSD, HDD)"]
        P["Client-Side E2EE Crypt Vaults"]
    end

    A <--> B
    B <--> C
    B --> F
    D --> F
    F <--> G
    F --> E
    E <--> H
    H --> I
    H --> J
    J --> K
    K <--> L
    K <--> M
    K <--> N
    K <--> O
    K <--> P
```

---

## 📚 Wiki Documentation Index

Explore the detailed guides below to install, configure, and master UnifyCloud:

### 1. [Installation Guide](Installation-Guide)
Step-by-step instructions for installing and running UnifyCloud on all supported operating systems:
- **Android**: Installing via F-Droid, APK releases (`arm64-v8a`, `armeabi-v7a`, `x86_64`, universal), ADB, All Files Access, notification permissions, and battery optimization setup.
- **Linux**: Installing the standalone `.flatpak` bundle, Flathub package, or native `.tar.gz` release, plus Flatpak sandbox permissions and XDG Autostart.
- **Windows**: Per-user `.exe` installer (no UAC required), portable `.zip` archive, SHA-256 verification, and SmartScreen notes.
- **macOS & iOS**: Installing `.dmg` / `.app` bundles, Gatekeeper notes, and iOS TestFlight / sideloading.
- **Desktop System Integration**: System Tray (live transfer & sync status), `--background` / `--minimized` flags, and Linux XDG Autostart.
- **Building from Source & Release Automation**: Full toolchain prerequisites (Flutter 3.50+, Go 1.26+, Android NDK r28, Visual Studio 2022 + Inno Setup 6) and `scripts/release.sh`.

### 2. [Configuring Drives](Configuring-Drives)
How to connect and manage all supported cloud and physical storage providers:
- Full-screen **Add Cloud** setup for **Google Drive**, **Microsoft OneDrive** (Personal & Business/SharePoint), **Dropbox**, **Nextcloud / WebDAV**, **SSH / SFTP**, **Amazon S3 & S3-compatible** (MinIO, Wasabi, Cloudflare R2, Backblaze B2), and **Local Disk** (with quick-select mount chips).
- **Auto-Discovered Device Disks**: Internal storage, USB drives, SD cards, SSDs, and HDDs shown directly on Home and in the Explorer Disk Chooser, plus read-only/system partition filtering.
- **End-to-End Encrypted (Crypt) Vaults**: Wrapping any cloud account or local disk in client-side AES-256 encryption (including the one-click **Create Vault Here** shortcut).
- Managing quotas, launching Explorer, and disconnecting remotes cleanly.

### 3. [OAuth 2.0 Setup Guide](OAuth-Setup-Guide)
Detailed guide on OAuth 2.0 authentication:
- Understanding the **3-Tier Authentication Model** (UnifyCloud Official with PKCE S256 vs Rclone Built-in vs Personal Client ID).
- Why using your own personal Client ID and Secret guarantees 100% dedicated API quota and prevents `429 Too Many Requests` throttling.
- Step-by-step instructions for **Google Cloud Console**, **Microsoft Azure Portal / Entra ID**, and **Dropbox Developer Console**.
- Developer guide for overriding official production keys at build time via `--dart-define`.

### 4. [Setting Up Synchronization](Setting-up-Sync)
Everything you need to know about automated backups and synchronization:
- All **3 Sync Directions & 3 Sync Modes**: **Local → Remote** (`copy` incremental backup & `sync` mirror), **Remote → Local** (reverse pull & reverse mirror), and **Two-Way Mirror (`bisync`)** with safe first-run merging and conflict copy preservation.
- Syncing with **Cloud Accounts, Crypt Vaults, AND Auto-Discovered Device Disks** (including read-only source disks and unplugged-disk safeguards).
- All **8 Schedule Frequencies**, including **Daily at a set time** (24-hour clock picker).
- Full-screen rule creation, live file progress, **Sync All**, Desktop Tray sync status, persistent notifications, and startup crash self-healing.

### 5. [File Management & Transfers](File-Management-and-Transfers)
Mastering the UnifyCloud File Explorer and Transfer Engine:
- **Global Cross-Cloud & Cross-Drive Search**: Simultaneous search across clouds and Device Disks with glob wildcards, multi-drive scope selection, type/custom extension, size, depth, and folder filters, plus direct result actions.
- **Instant Navigation**: RAM LRU directory cache, Stale-While-Revalidate, priority FFI worker pool, and **Preload subfolders** (`Off`, `Balanced`, `Aggressive`) + desktop hover prefetching.
- **File Explorer, Pinned Favorites & Dual-Pane Commander Mode**: Disk Chooser (Cloud Accounts + Device Disks + `AES-256` badges), unified file & folder uploads, multi-selection batch actions, customizable long-press gestures, and cross-pane drag-and-drop.
- **Direct Cloud-to-Cloud Streaming Transfers, Transfer Manager & Notifications**: Zero-temp-disk streaming, concurrent worker queue, floating transfer pill, persistent OS notifications, and inline privacy-redacted GitLab bug reporting.
- **Preview Cache Policy & Personalization**: Configuring Size LRU / Time TTL preview cache cleanup, **4 Material 3 Color Themes**, and **Customizable Desktop Sidebar Quick Shortcuts**.

### 6. [Security & App Lock](Security-and-App-Lock)
How UnifyCloud protects your credentials, files, and device privacy:
- **Zero-Plaintext In-RAM Architecture**, startup token sanitization, OS Keystore/Keychain integration, and complete cache/credential wipe on **Clear All Credentials**.
- **Hardened App Lock**: 6-digit PIN (salted PBKDF2-HMAC-SHA256, 100k iterations), Biometrics, persisted brute-force exponential lockout backoff, foreground & background auto-lock timers, notification tap gating, and Android `FLAG_SECURE`.
- **Client-Side AES-256 Crypt Vaults & Zero-Leak Vault Previews**: Strict `0700` isolated vault preview directory automatically wiped on App Lock, startup, and exit.
- **Privacy-First GitLab Bug Reporting**: Automatic redaction of tokens, passwords, salts, URL credentials, auth headers, and local OS usernames before opening a GitLab issue.

### 7. [Troubleshooting & FAQ](Troubleshooting-and-FAQ)
Solutions for common scenarios and frequently asked questions:
- OAuth port `53682` conflicts, Google "Unverified App" & Error 400, OneDrive redirect URI mismatches, and HTTP 429 rate limits.
- Android battery optimization, All Files Access, and notification permissions.
- Linux Secret Service / Keyring setup, Flatpak mount overrides, System Tray close behavior, and read-only / hidden Device Disks.
- Two-Way Mirror (`bisync`) conflict copies, Preview Cache management, PIN lockout cooldowns, privacy-redacted bug reporting, themes, and supported languages.

---

## 🤝 Project Links & Community

- **Project Website**: [https://unifycloud.leonardobani.dev/](https://unifycloud.leonardobani.dev/)
- **Privacy Policy**: [https://unifycloud.leonardobani.dev/privacy.html](https://unifycloud.leonardobani.dev/privacy.html)
- **Terms & Support**: [https://unifycloud.leonardobani.dev/terms.html](https://unifycloud.leonardobani.dev/terms.html)
- **GitLab Repository**: [https://gitlab.com/unifycloud-app/unifycloud](https://gitlab.com/unifycloud-app/unifycloud)
- **Issue Tracker & Feature Requests**: [https://gitlab.com/unifycloud-app/unifycloud/-/issues](https://gitlab.com/unifycloud-app/unifycloud/-/issues)
- **License**: [GNU General Public License v3.0 (GPL-3.0)](https://gitlab.com/unifycloud-app/unifycloud/-/blob/master/LICENSE)
