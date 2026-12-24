# UnifyCloud ☁️

<p align="center">
  <img src="unifycloudLogo.png" alt="UnifyCloud Logo" width="110" />
</p>

**One open-source app to browse, search, preview, encrypt, transfer, and synchronize every cloud and physical drive you own—without trackers, subscriptions, or vendor lock-in.**

**UnifyCloud** is a free and open-source (**GPL-3.0**), cross-platform multi-cloud file manager and automated backup suite for **Android, Linux, Windows, macOS, and iOS**. Built with **Flutter (Material 3)** and powered by an embedded native **Go (Rclone)** engine via high-performance **Dart C-FFI**, it brings **Google Drive**, **Microsoft OneDrive**, **Dropbox**, **Nextcloud / WebDAV**, **SSH / SFTP**, **Amazon S3 (and MinIO, Wasabi, Cloudflare R2, Backblaze B2)**, **Shared with me**, **Cloud Trash**, **Local Disks**, **auto-discovered USB / SD / SSD / HDD Device Disks**, and **client-side AES-256 Crypt Vaults** into one fast, privacy-first workspace.

🌐 **[Website](https://unifycloud.leonardobani.dev/)** · 📚 **[GitLab Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/home)** · 📦 **[Downloads & Releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases)** · 🛡️ **[Privacy Policy](https://unifycloud.leonardobani.dev/privacy.html)** · 📄 **[Terms & Support](https://unifycloud.leonardobani.dev/terms.html)**

---

### Why UnifyCloud? What Standard Google Drive (and Stock Cloud Apps) Don't Offer

Official cloud apps lock you inside a single provider, force downloads through your local disk just to move files between accounts, burn mobile data downloading full files for previews, scan your unencrypted files, and offer only rigid backup options. UnifyCloud gives you capabilities rarely found together in any single desktop or mobile app:

| Capability | Standard Google Drive App | UnifyCloud |
|---|---|---|
| **Parallel Global Search Across Every Cloud & Disk** | Only searches one Google account at a time | Scans **all clouds, Shared with me, encrypted Crypt vaults, and USB/SD/SSD disks in parallel** with glob wildcards, filters & custom default scope |
| **Direct Drive-to-Drive / Cloud-to-Cloud Transfers** | Must download locally first, then manually re-upload | **Streams directly in memory chunks** between any two clouds, shared folders, or physical disks—zero temp disk bottleneck |
| **Every Backup & Sync Strategy** | Basic sync only; no reverse pull, no external-disk rules, no set-time daily schedule | **Incremental Backup (`copy`)**, **1:1 Mirror (`sync`)**, **Reverse Pull (`Remote → Local`)**, and **Two-Way Mirror (`bisync`)** with **Daily Set-Time** schedules |
| **Zero-Full-Download Thumbnails & QuickPeek** | Tied to one provider's servers | **Bounded-bandwidth thumbnails** (native APIs + 64 KB EXIF range reads, 512 KB cap) + **in-app Photo & range-streamed Video QuickPeek** across every cloud & Crypt vault |
| **Zero-Knowledge Client-Side Encryption** | Provider holds the keys and can scan/index files | Wrap any cloud or USB folder in a portable **AES-256-CTR + Poly1305 Crypt Vault** (encrypts contents, filenames & folders) |
| **Dual-Pane File Commander** | Single-pane web/mobile browser | **Landscape-aware Dual-Pane Commander Mode** (600 px safe floor) with cross-pane drag-and-drop & F5–F8 batch actions |
| **Unified Clouds + Shared + Trash + Physical Disks** | Single-cloud silo | Unifies **8 storage backends, Shared with me, Cloud Trash, OS cloud deep links, and auto-discovered USB/SD/SSD/HDD disks** |
| **Privacy, Telemetry & Credential Storage** | Proprietary, telemetry-enabled | **100% FOSS (GPL-3.0)**, **zero telemetry**, **zero plaintext config on disk** (OS Keystore ➔ Go RAM only) |

---

## 🌟 Key Features

### 1. 🔍 Parallel Global Cross-Cloud & Cross-Drive Search
Stop opening five different browser tabs and apps to find one document. UnifyCloud scans **connected cloud accounts, Shared with me folders, AES-256 Crypt vaults, and mounted Device Disks concurrently** (up to 8 parallel workers):
- **Configurable Default Scope**: Choose which categories (**Clouds**, **Shared**, **Local**) and individual drives are searched by default, or pick any custom mix per search.
- **Powerful Matching & Filter Chips**: Case-insensitive substring search, **glob wildcards** (`*.pdf`, `IMG_2026*.jpg`, `report_202?.docx`), path-fragment queries (`2026/invoices`), **File Type** presets or **Custom `.ext`**, **File Size** (`< 1 MB` to `> 1 GB`), **Max Folder Depth**, and **Folders** toggle.
- **Live Streaming Results & Instant Actions**: Results stream in real time with thumbnails and a live scan counter. Tap to **Open** (including QuickPeek), jump to its **Containing Folder**, **Copy / Cut** straight to another cloud, or **Delete**.

### 2. 🖼️ Zero-Full-Download Thumbnails & In-App Photo / Video QuickPeek
Preview your media across every cloud, S3 bucket, SFTP server, and encrypted Crypt vault without wasting bandwidth or waiting on full downloads:
- **Zero-Full-Download File Thumbnails**: Renders lightweight visual previews (~15–30 KB) for images, PDFs, Office docs, and videos using native cloud thumbnail APIs, **64 KB EXIF header range reads** (on S3, SFTP, and generic WebDAV), a hard **512 KB** cap, and 3 data-saving modes (**Wi-Fi & local only**, **Always**, **Off**).
- **Photo QuickPeek**: Google Photos-style full-screen viewer with swipe navigation, pinch-to-zoom, 90° rotation, EXIF/source details, and **Data Saver HD preview** mode (auto-upgrading to full original on zoom `> 1.8×` or on demand).
- **Video QuickPeek**: Stream videos directly inside UnifyCloud via a loopback-only tokenized Go HTTP range-streaming server with speed, loop, mute, and seek controls—plus per-type **Photos / Videos** toggles in Settings.

### 3. 🤝 Shared with Me, Cloud Trash, In-App Cloud Links & Native Web Apps
- **Shared with Me & Drive Section Switcher**: Switch cleanly between **Private**, **Shared** (Google Drive, OneDrive, Dropbox, Nextcloud), and **Trash** right inside Explorer; inspect owner & Viewer/Editor badges; and **Copy to My Cloud** straight into any of your own drives.
- **Cloud Trash (Recycle Bin)**: Browse, **Restore**, **Delete permanently**, and **Empty Trash** directly inside UnifyCloud for Google Drive, Dropbox, and Nextcloud / ownCloud.
- **In-App Cloud Links & OS Deep Links**: Paste any Google Drive, OneDrive/SharePoint, Dropbox, or Nextcloud link in the Home AppBar—or open it via Android/Linux OS deep links and desktop CLI args—to view, browse, or copy it straight inside UnifyCloud.
- **3-Way Native Web Apps & `.link.html` Support**: Open Google Docs, Sheets, Slides, Microsoft Office docs, and unexportable Google Workspace `.link.html` items in their native web apps with **Cloud and local**, **Only cloud**, or **Off** modes.

### 4. ⚡ Direct Drive-to-Drive & Cloud-to-Cloud Streaming Transfers
Move data effortlessly across ecosystems—Google Drive to OneDrive, Dropbox to Nextcloud, S3 to SFTP, Shared with me to your personal drive, or a USB SSD directly into an encrypted cloud vault:
- **Zero Local Disk Bottleneck**: Streams files directly between source and destination backends in memory chunks—no temporary local copies.
- **Native Server-Side Moves & Auto-Refresh**: Same-remote renames/moves relocate server-side without re-uploading, and open Explorer panes and storage quotas auto-refresh on completion.
- **Multi-Cloud Clipboard & Transfer Manager**: Copy or cut single items or multi-selected batches across providers and monitor live speeds, percentages, and ETAs (up to 4 concurrent transfers with automatic queueing, cancel, and retry).

### 5. 🔄 Every Type of Backup & Sync (Local → Remote, Reverse Pull & True Two-Way Mirror)
UnifyCloud replaces rigid single-purpose sync tools with **3 directions**, **3 sync engines**, and **8 schedule options** targeting any cloud, Crypt vault, or external Device Disk:
- **Incremental Backup (`Local → Remote`, `copy`)**: Uploads only new/modified files—**files deleted locally are NEVER deleted remotely** (ransomware-safe archives & photo backups).
- **1:1 Mirror Sync (`Local → Remote`, `sync`)**: Keeps the destination an exact mirror of your local folder.
- **Reverse Pull & Reverse Mirror (`Remote → Local`, `copy` or `sync`)**: Pull cloud folders—or even **read-only SD cards / USB archives**—down to your device, or keep an exact offline local mirror.
- **True Two-Way Mirror (`bisync`)**: Genuine bidirectional sync across Linux, Windows, macOS, and Android with safe first-run merging and automatic newer-wins + numbered conflict copy preservation.
- **Flexible Schedules Including Daily at a Set Time**: **Manual**, **15m**, **30m**, **1h**, **6h**, **12h**, **Daily (24h)**, or **Daily at a set time** (24-hour clock picker, e.g. `22:00`), **Sync All**, live file counts, Desktop Tray sync status, and startup crash self-healing.

### 6. 🔒 Zero-Knowledge Client-Side AES-256 Crypt Vaults on Any Cloud
- **Full Content & Metadata Encryption**: Encrypts file contents (**AES-256-CTR + Poly1305**), file names, and directory names client-side on top of any cloud or local disk—with a one-click **Create Encrypted Vault here...** shortcut on every cloud card.
- **100% Standard Rclone Crypt Portability**: Mount or decrypt your vault anywhere using the official Rclone CLI with your master password and salt.
- **Zero-Leak Vault Previews & Thumbnail Isolation**: Decrypted Crypt previews live in a private `0700` ephemeral temp folder—strictly isolated from regular previews and disk thumbnail caches—and are **automatically wiped on App Lock, startup, and exit**.

### 7. 🖥️ Landscape-Aware Dual-Pane Commander & Auto-Discovered Device Disks
- **Landscape-Aware Dual-Pane Commander Mode**: Configure **Landscape** *(default)*, **Yes**, or **No** with a safe **600 px** minimum width floor; drag and drop directly across panes or into subfolders; and use the **F5 Copy / F6 Move / F7 New Folder / F8 Delete** Commander bar.
- **Auto-Discovered Device Disks (Internal, USB, SD Cards, SSDs & HDDs)**: Automatically detects mounted volumes across Linux, Windows, macOS, and Android with host-aware icons, capacity bars, read-only/system partition filtering, direct zero-copy opening, and full participation in Global Search, Dual-Pane transfers, and Sync rules.
- **Instant Browsing (Warm Cache & Prefetching)**: RAM-only LRU directory cache with Stale-While-Revalidate, warm Go Fs & OAuth transport cache, priority 3-worker FFI pool, desktop hover prefetching, and configurable **Off / Balanced / Aggressive** subfolder preloading.
- **Power-User Extras**: Unified file & recursive folder uploads, multi-selection batch actions, customizable touch long-press gestures, Home-pinned favorites, and native public share links.

### 8. 🛡️ Zero-Plaintext In-RAM Security, Hardened App Lock & Managed Cache
- **Zero Plaintext on Disk**: Credentials stay encrypted in your OS Keystore/Keychain (Android Keystore, Apple Keychain, Linux Secret Service, Windows DPAPI) and decrypt strictly into Go RAM—never writing plaintext `rclone.conf` files.
- **Hardened App Lock**: Salted **PBKDF2-HMAC-SHA256** (100k iterations) 6-digit PIN + **Biometrics**, **persisted brute-force exponential lockout** (5 attempts ➔ 30s to 15m cooldown), background & foreground auto-lock, notification/deep-link gating, and Android **`FLAG_SECURE`** screenshot/Recents blocking while locked.
- **Audited Network & Memory Safety**: SSRF, cross-origin Bearer token, and HTTPS-downgrade guards on cloud URLs/redirects; loopback-only tokenized video streaming; configurable **Preview Cache Policy** (Size LRU `25–10240 MB` or Time TTL `1–720 hours`); and full RAM/cache/stream purge on **Clear All Credentials**.
- **Privacy-First Bug Reports & Feedback**: One-click **Report Issue** strips tokens, passwords, salts, headers, and local OS usernames before previewing a GitLab issue, and **Feedback & Help** opens a no-account GitLab Service Desk email dialog.

### 9. ✨ 7-Section Searchable Settings, Quick Guide, Cross-OS Autostart & Themes
- **7 Adaptive Settings Sub-Screens + Live Search**: Clean category hub / desktop master-detail layout with instant multi-token search across all settings, plus an interactive **4-page Quick Guide** setup wizard.
- **Native Desktop & Mobile Integration**: Monochrome template-tinted **System Tray** with live transfer & sync status, `--background` / `--minimized` startup flags, **cross-platform Autostart on Boot** (Linux Flatpak XDG Background Portal, Native Linux/AppImage `.desktop`, Windows Registry, macOS LaunchAgent), Android Foreground Service, and per-category OS notifications.
- **4 Material 3 Themes & 6 Languages**: **UnifyCloud**, **Cosmic**, **Follow Device** *(Material You)*, and **Classic Blue** (Light / Dark / System), customizable desktop sidebar quick shortcuts, and **English, Italian, French, Polish, Spanish, and Arabic** (or System default).

---

## 📖 User Guide

All guides live in the **[GitLab Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/home)** (source in [`docs/wiki/`](docs/wiki/)) — jump straight to what you need:

- **[Installation Guide](docs/wiki/Installation-Guide.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/Installation-Guide)) — Install on Android, Linux, Windows, macOS, or iOS, configure Tray & cross-OS Autostart, or build from source.
- **[Configuring Drives](docs/wiki/Configuring-Drives.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/Configuring-Drives)) — Connect clouds, auto-discovered Device Disks, and AES-256 Crypt Vaults.
- **[OAuth 2.0 Setup](docs/wiki/OAuth-Setup-Guide.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/OAuth-Setup-Guide)) — Optional personal Client ID & Secret setup for dedicated API quotas.
- **[File Management & Transfers](docs/wiki/File-Management-and-Transfers.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/File-Management-and-Transfers)) — Parallel Global Search, Thumbnails, Photo & Video QuickPeek, Shared with me, Cloud Trash, Cloud Links, Web Apps, Dual-Pane Commander, transfers, cache, settings & themes.
- **[Setting Up Sync](docs/wiki/Setting-up-Sync.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/Setting-up-Sync)) — Incremental backup, 1:1 mirror, reverse pull, Two-Way Mirror (`bisync`), Device Disks, and Daily Set-Time schedules.
- **[Security & App Lock](docs/wiki/Security-and-App-Lock.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/Security-and-App-Lock)) — Zero-plaintext RAM storage, PIN/Biometrics lockout, isolated Crypt previews, network/stream hardening, and redacted bug reports.
- **[Troubleshooting & FAQ](docs/wiki/Troubleshooting-and-FAQ.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/Troubleshooting-and-FAQ)) — OAuth, Android, Linux/Flatpak, Windows, Thumbnails, QuickPeek, Trash, sync, and cache fixes.
- **[Wiki Home & Architecture](docs/wiki/home.md)** ([Wiki](https://gitlab.com/unifycloud-app/unifycloud/-/wikis/home)) — Full overview and system architecture.

---

## 📄 License

This project is free and open-source software licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see the [LICENSE](LICENSE) file for the full license text.

Copyright © 2026 [Leonardo Bani](https://leonardobani.dev).
