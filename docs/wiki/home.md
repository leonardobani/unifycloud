# Welcome to the UnifyCloud Wiki ☁️

**UnifyCloud** is a free and open-source (GPL-3.0), cross-platform multi-cloud storage manager and automated synchronization suite. Built with **Flutter (Material 3)** and powered by an embedded native **Go (Rclone)** engine via high-performance **Dart C-FFI**, UnifyCloud unifies your scattered cloud accounts, shared folders, cloud trash bins, encrypted vaults, and local/external device disks into one fast, privacy-first application.

---

## 🌟 Key Capabilities at a Glance

| Feature | Description |
|---|---|
| **Multi-Cloud & Device Disk Aggregation** | Connect Google Drive, Microsoft OneDrive, Dropbox, Nextcloud/WebDAV, SFTP, Amazon S3, and Local Storage alongside auto-discovered **Device Disks** (Internal storage, USB drives, SD cards, SSDs, and HDDs) with host-aware device icons. |
| **Parallel Global Search & Default Scope** | Search concurrently (up to 8 parallel workers) across connected clouds, **Shared with me**, E2EE Crypt vaults, and local/external disks with glob wildcards (`*.pdf`), type/custom extension, size, and depth filters, plus configurable default categories and per-drive overrides. |
| **Zero-Full-Download File Thumbnails** | Render lightweight visual previews (~15–30 KB) for images, PDFs, Office docs, and videos via native cloud thumbnail APIs and 64 KB EXIF range reads (512 KB hard cap), with **Wi-Fi & local only**, **Always**, and **Off** data-saving modes. |
| **In-App Photo & Video QuickPeek** | Google Photos-style full-screen **Photo QuickPeek** (swipe, pinch-to-zoom, 90° rotate, EXIF/source info, Data Saver HD preview with zoom-to-original) and **Video QuickPeek** powered by an embedded Go HTTP range-streaming server, with per-type toggles in Settings. |
| **Shared with Me, Cloud Trash & Cloud Links** | Browse per-cloud **Shared with me** folders (Google Drive, OneDrive, Dropbox, Nextcloud) and **Copy to My Cloud**, manage **Cloud Trash** (restore, delete permanently, empty trash on Google Drive, Dropbox, Nextcloud), and open **cloud links & OS deep links** directly inside UnifyCloud. |
| **Cloud Web Apps & Google Workspace Support** | Open Google Docs, Sheets, Slides, Microsoft Office docs, and unexportable Google Workspace `.link.html` items directly in their native web apps—with a 3-way setting (**Cloud and local**, **Only cloud**, or **Off**). |
| **Direct Cloud-to-Cloud & Drive-to-Drive Transfers** | Copy or move files directly between any two clouds—or between a USB/SD card and an encrypted cloud vault—streaming in memory chunks without temporary local disk copies, with automatic refresh of open Explorer panes and quotas on completion. |
| **Every Backup & Sync Strategy** | Configure **Local → Remote** (Incremental Backup `copy` or Mirror `sync`), **Remote → Local** (reverse pull or reverse mirror), or true **Two-Way Mirror (`bisync`)** with conflict preservation, targeting any cloud, Crypt vault, or external Device Disk, including **Daily at a set time** scheduling. |
| **Instant Browsing (Warm Cache & Prefetching)** | RAM-only LRU directory cache with Stale-While-Revalidate, a warm Go Rclone Fs cache, a priority 3-worker FFI pool, and configurable speculative subfolder & desktop hover prefetching (`Off`, `Balanced`, `Aggressive`). |
| **Landscape-Aware Dual-Pane Commander Mode** | Side-by-side file managers (`Yes`, `Landscape`, or `No` with a safe 600 px width floor), responsive **Private / Shared / Trash** section switcher, cross-pane and subfolder drag-and-drop, F5–F8 Commander actions, multi-selection batch operations, and customizable touch long-press gestures. |
| **End-to-End Encryption (Crypt Vaults)** | Protect sensitive files with client-side **AES-256-CTR + Poly1305** encryption (contents, filenames, directory names) on top of any cloud with a one-click **Create Vault Here** shortcut—100% compatible with standard Rclone Crypt. |
| **Zero-Plaintext In-RAM Security & Hardened App Lock** | Credentials live encrypted in the OS Keystore/Keychain and decrypt only into Go RAM (never plaintext on disk). Protected by a 6-digit PIN (salted PBKDF2-HMAC-SHA256) + Biometrics, persisted brute-force lockout backoff, foreground/background auto-lock, Android `FLAG_SECURE`, isolated `0700` Crypt vault previews wiped on lock/exit, and SSRF/redirect-hardened Go networking. |
| **7-Section Searchable Settings & Quick Guide** | Adaptive 7-section Settings hub (*Appearance*, *Files*, *Storage*, *Notifications*, *Desktop*, *Security*, *About*) with instant live search, an interactive **4-page Quick Guide** wizard, **4 Material 3 themes** (*UnifyCloud*, *Cosmic*, *Follow Device*, *Classic Blue*), **6 languages**, and in-app **Feedback & Help** email dialog (GitLab Service Desk). |
| **Cross-Platform Background, Tray & Autostart** | Android Foreground Service and persistent notifications; Desktop System Tray (monochrome template-tinted icon with live transfer & sync status), `--background` / `--minimized` flags, and cross-platform **Autostart on Boot** (Linux Flatpak XDG Background Portal, Native Linux/AppImage `.desktop`, Windows Registry, macOS LaunchAgent). |

---

## 🏗️ System Architecture

UnifyCloud combines Material 3 UI rendering in Flutter with an embedded native Go/Rclone storage, media streaming, search, and synchronization engine:

```mermaid
flowchart TD
    subgraph UI["Flutter Frontend (Dart 3.14+ / Flutter 3.50+)"]
        A["Material 3 Responsive UI<br>4 Themes / 7-Section Searchable Settings / Quick Guide / Dual-Pane"]
        B["State Management<br>Riverpod 3 Notifiers (Accounts, Mounts, Search, Sync, Transfers)"]
        C["Media & Views<br>Photo & Video QuickPeek / Shared & Trash / Cloud Link Resolver"]
        D["Platform Services<br>Foreground Service / System Tray / Notifications / Cross-OS Autostart"]
    end

    subgraph FFI["Dart C-FFI Bridge & Smart Caching"]
        E["Generated C Bindings<br>ffigen + Priority 3-Worker Isolate Pool"]
        F["Service Layer<br>RcloneService / OAuth / Thumbnails / QuickPeek / CloudLinks / BugReport"]
        G["RAM LRU Caches<br>SWR Directory Cache + Speculative Prefetcher + 2-Tier Thumbnail Cache"]
    end

    subgraph Core["Native Embedded Go Engine (CGO)"]
        H["librclone_wrapper<br>C-Shared Dynamic Library + Warm Fs & OAuth Transport Cache"]
        I["In-Memory Config Storage<br>Zero Plaintext on Disk"]
        J["Async & Media Engines<br>Transfers / Copy-Sync-Bisync / Parallel Search / Trash / Shared / Range Streamer"]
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
- **Android**: Installing via Google Play / F-Droid, APK releases (`arm64-v8a`, `armeabi-v7a`, `x86_64`, universal), ADB, All Files Access, notification permissions, and battery optimization setup.
- **Linux**: Installing the standalone `.flatpak` bundle, Flathub package, or native `.tar.gz` release, plus updated Flatpak sandbox permissions (including PulseAudio for Video QuickPeek and SNI tray permissions).
- **Windows**: Per-user `.exe` installer (no UAC required), portable `.zip` archive, SHA-256 verification, and SmartScreen notes.
- **macOS & iOS**: Installing `.dmg` / `.app` bundles, Gatekeeper notes, and iOS TestFlight / sideloading.
- **Desktop System Integration**: Monochrome template-tinted System Tray (live transfer & sync status), `--background` / `--minimized` flags, and cross-platform **Autostart on Boot** (Linux Flatpak XDG Background Portal, Native Linux/AppImage `.desktop`, Windows Registry, macOS LaunchAgent).
- **Building from Source & Release Automation**: Full toolchain prerequisites (Flutter 3.50+, Go 1.26+, Android NDK r28, Visual Studio 2022 + Inno Setup 6) and `scripts/release.sh`.

### 2. [Configuring Drives](Configuring-Drives)
How to connect and manage all supported cloud and physical storage providers:
- Full-screen **Connect New Cloud** setup for **Google Drive**, **Microsoft OneDrive** (Personal & Business/SharePoint), **Dropbox**, **Nextcloud / WebDAV**, **SSH / SFTP**, **Amazon S3 & S3-compatible** (MinIO, Wasabi, Cloudflare R2, Backblaze B2), and **Local Disk** (with quick-select mount chips).
- **Auto-Discovered Device Disks**: Internal storage, USB drives, SD cards, SSDs, and HDDs shown directly on Home (with host-aware icons and a dedicated **Refresh Device Disks** action) and in the Explorer Disk Chooser, plus read-only/system partition filtering.
- **End-to-End Encrypted (Crypt) Vaults**: Wrapping any cloud account or local disk in client-side AES-256 encryption (including the one-click **Create Vault Here** shortcut).
- Home AppBar actions (**Open cloud link**, **Global Search**, **Refresh**, **Settings**), aligned cloud card actions (**Private / Shared / Trash**), and clean disconnection.

### 3. [OAuth 2.0 Setup Guide](OAuth-Setup-Guide)
Detailed guide on OAuth 2.0 authentication:
- Understanding the **3-Tier Authentication Model** (UnifyCloud Official with PKCE S256 for Google Drive, Rclone Fallback for OneDrive/Dropbox while official keys are coming soon, and Personal Client ID for all three).
- Why using your own personal Client ID and Secret guarantees 100% dedicated API quota and prevents `429 Too Many Requests` throttling.
- Step-by-step instructions for **Google Cloud Console**, **Microsoft Azure Portal / Entra ID**, and **Dropbox Developer Console**.
- Developer guide for injecting or overriding official production keys at build time via `--dart-define`.

### 4. [Setting Up Synchronization](Setting-up-Sync)
Everything you need to know about automated backups and synchronization:
- All **3 Sync Directions & 3 Sync Modes**: **Local → Remote** (`copy` incremental backup & `sync` mirror), **Remote → Local** (reverse pull & reverse mirror), and **Two-Way Mirror (`bisync`)** with safe first-run merging and conflict copy preservation.
- Syncing with **Cloud Accounts, Crypt Vaults, AND Auto-Discovered Device Disks** (including read-only source disks and unplugged-disk safeguards).
- All **8 Schedule Frequencies**, including **Daily at a set time** (24-hour clock picker).
- Full-screen rule creation, live file progress, **Sync All**, automatic pane & quota refresh on completion, Desktop Tray sync status, persistent notifications, and startup crash self-healing.

### 5. [File Management, Search, QuickPeek & Transfers](File-Management-and-Transfers)
Mastering the UnifyCloud File Explorer, media viewers, and Transfer Engine:
- **Parallel Global Search & Default Search Scope**: Concurrent scanning (up to 8 drives in parallel) across clouds, Shared with me, Crypt vaults, and Device Disks with glob wildcards, filters, and configurable default categories + per-drive overrides.
- **Zero-Full-Download File Thumbnails**: Lightweight visual previews (images, PDFs, Office docs, videos) with bounded bandwidth (64 KB EXIF range reads, 512 KB hard cap) and 3 data-saving modes.
- **In-App Photo & Video QuickPeek**: Google Photos-style full-screen photo viewer (Data Saver HD preview + zoom-to-original) and native Go HTTP range-streamed video playback.
- **Shared with Me, Cloud Trash & In-App Cloud Links**: Responsive **Private / Shared / Trash** section switcher, **Copy to My Cloud**, restore/delete/empty Trash, OS deep links & paste-link resolver, and **3-way Native Web Apps** setting (including unexportable Google Workspace `.link.html` items).
- **Landscape-Aware Dual-Pane Commander Mode & Transfers**: `Yes` / `Landscape` / `No` modes (600 px safe width floor), warm cache & speculative prefetching, Pinned Favorites, unified uploads, multi-selection, direct cloud-to-cloud streaming with auto-refreshing panes/quotas, Preview Cache Policy, **7-section searchable Settings**, **4-page Quick Guide**, **4 Material 3 themes**, and customizable sidebar shortcuts.

### 6. [Security & App Lock](Security-and-App-Lock)
How UnifyCloud protects your credentials, media streams, files, and device privacy:
- **Zero-Plaintext In-RAM Architecture**, startup token sanitization, OS Keystore/Keychain integration, and complete credential, stream, thumbnail, and cache wipe on **Clear All Credentials**.
- **Hardened App Lock**: 6-digit PIN (salted PBKDF2-HMAC-SHA256, 100k iterations), Biometrics, persisted brute-force exponential lockout backoff, foreground & background auto-lock timers, notification tap gating, and Android `FLAG_SECURE`.
- **Client-Side AES-256 Crypt Vaults & Zero-Leak Previews**: Strict `0700` isolated vault preview directory automatically wiped on App Lock, startup, and exit, plus Crypt thumbnail isolation.
- **Network, Streaming & Memory Hardening**: SSRF/Bearer/HTTPS redirect guards, loopback-only tokenized range streaming, EXIF offset safety, Nextcloud userinfo stripping, Trash ID validation, and privacy-redacted GitLab bug reporting + Service Desk feedback.

### 7. [Troubleshooting & FAQ](Troubleshooting-and-FAQ)
Solutions for common scenarios and frequently asked questions:
- OAuth port `53682` conflicts, Google "Unverified App" & Error 400, OneDrive redirect URI mismatches, HTTP 429 rate limits, and OAuth "Coming soon" fallback behavior.
- Android battery optimization, All Files Access, and notification permissions.
- Linux Secret Service / Keyring setup, Flatpak mount overrides & Background Portal autostart, System Tray behavior, and read-only / hidden Device Disks.
- Thumbnails, Photo & Video QuickPeek playback, Cloud Trash & Dropbox retention, Shared with me, Cloud Links, Cloud Web Apps, Two-Way Mirror (`bisync`) conflict copies, Preview Cache management, PIN lockout cooldowns, privacy-redacted bug reporting, GitLab Service Desk email feedback, themes, and supported languages.

---

## 🤝 Project Links & Community

- **Project Website**: [https://unifycloud.leonardobani.dev/](https://unifycloud.leonardobani.dev/)
- **Privacy Policy**: [https://unifycloud.leonardobani.dev/privacy.html](https://unifycloud.leonardobani.dev/privacy.html)
- **Terms & Support**: [https://unifycloud.leonardobani.dev/terms.html](https://unifycloud.leonardobani.dev/terms.html)
- **GitLab Repository**: [https://gitlab.com/unifycloud-app/unifycloud](https://gitlab.com/unifycloud-app/unifycloud)
- **Issue Tracker & Feature Requests**: [https://gitlab.com/unifycloud-app/unifycloud/-/issues](https://gitlab.com/unifycloud-app/unifycloud/-/issues)
- **License**: [GNU General Public License v3.0 (GPL-3.0)](https://gitlab.com/unifycloud-app/unifycloud/-/blob/master/LICENSE)
