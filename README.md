# UnifyCloud ☁️

<p align="center">
  <img src="unifycloudLogo.png" alt="UnifyCloud Logo" width="110" />
</p>

**One open-source app to browse, search, encrypt, transfer, and synchronize every cloud and physical drive you own—without trackers, subscriptions, or vendor lock-in.**

**UnifyCloud** is a free and open-source (**GPL-3.0**), cross-platform multi-cloud file manager and automated backup suite for **Android, Linux, Windows, macOS, and iOS**. Built with **Flutter (Material 3)** and powered by an embedded native **Go (Rclone)** engine via high-performance **Dart C-FFI**, it brings **Google Drive**, **Microsoft OneDrive**, **Dropbox**, **Nextcloud / WebDAV**, **SSH / SFTP**, **Amazon S3 (and MinIO, Wasabi, Cloudflare R2, Backblaze B2)**, **Local Disks**, **auto-discovered USB / SD / SSD / HDD Device Disks**, and **client-side AES-256 Crypt Vaults** into one fast, privacy-first workspace.

🌐 **[Website](https://unifycloud.leonardobani.dev/)** · 📚 **[GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/home)** · 📦 **[Downloads & Releases](https://gitlab.com/leonardobani/unifycloud/-/releases)** · 🛡️ **[Privacy Policy](https://unifycloud.leonardobani.dev/privacy.html)** · 📄 **[Terms & Support](https://unifycloud.leonardobani.dev/terms.html)**

---

### Why UnifyCloud? What Standard Google Drive (and Stock Cloud Apps) Don't Offer

Official cloud apps lock you inside a single provider, force downloads through your local disk just to move files between accounts, scan your unencrypted files, and offer only rigid backup options. UnifyCloud gives you capabilities rarely found together in any single desktop or mobile app:

| Capability | Standard Google Drive App | UnifyCloud |
|---|---|---|
| **Global Search Across Every Cloud & Local Disk** | Only searches one Google account at a time | Searches **all clouds, encrypted Crypt vaults, and USB/SD/SSD disks simultaneously** with glob wildcards & filters |
| **Direct Drive-to-Drive / Cloud-to-Cloud Transfers** | Must download locally first, then manually re-upload | **Streams directly in memory chunks** between any two clouds or physical disks—zero temp disk bottleneck |
| **Every Backup & Sync Strategy** | Basic sync only; no reverse pull, no custom external-disk rules, no set-time daily schedule | **Incremental Backup (`copy`)**, **1:1 Mirror (`sync`)**, **Reverse Pull (`Remote → Local`)**, and **Two-Way Mirror (`bisync`)** with **Daily Set-Time** schedules |
| **Zero-Knowledge Client-Side Encryption** | Provider holds the keys and can scan/index files | Wrap any cloud or USB folder in a portable **AES-256-CTR + Poly1305 Crypt Vault** (encrypts contents, filenames & folders) |
| **Dual-Pane File Commander** | Single-pane web/mobile browser | **Side-by-side Dual-Pane Commander Mode** with cross-pane drag-and-drop & F5–F8 batch actions |
| **Unified Storage + Physical Disks** | Cloud-only silo | Combines **8 cloud/storage backends + auto-discovered USB, SD cards, SSDs & HDDs** in one dashboard |
| **Privacy, Telemetry & Credential Storage** | Proprietary, telemetry-enabled | **100% FOSS (GPL-3.0)**, **zero telemetry**, **zero plaintext config on disk** (OS Keystore ➔ Go RAM only) |

---

## 🌟 Key Features

### 1. 🔍 Global Cross-Cloud & Cross-Drive Search
Stop opening five different browser tabs and apps to find one document. UnifyCloud searches **every connected cloud account, AES-256 Crypt vault, and mounted Device Disk at once**:
- **Powerful Matching**: Case-insensitive substring search, **glob wildcards** (`*.pdf`, `IMG_2026*.jpg`, `report_202?.docx`), and path-fragment queries (`2026/invoices`).
- **Precision Filter Chips**: Scope to **All drives** or multi-select any exact mix of Cloud Accounts and Device Disks; filter by **File Type** (*Documents, Images, Videos, Audio, Archives*, or **Custom `.ext`**), **File Size** (`< 1 MB` to `> 1 GB`), **Max Folder Depth** (`1–5` or unlimited), and whether to include **Folders**.
- **Live Streaming Results & Instant Actions**: Results stream in real time from the native Go search engine with a live file/folder scan counter and **Stop** button. Tap any result to **Open**, jump straight to its **Containing Folder**, **Copy / Cut** straight to another cloud, or **Delete**.

### 2. ⚡ Direct Drive-to-Drive & Cloud-to-Cloud Streaming Transfers
Move data effortlessly across ecosystems—Google Drive to OneDrive, Dropbox to Nextcloud, S3 to SFTP, or a plugged-in USB SSD directly into an encrypted cloud vault:
- **Zero Local Disk Bottleneck**: Streams files directly between source and destination backends in memory chunks—no temporary downloads filling up your laptop or phone storage.
- **Native Server-Side Moves**: Renaming or moving items within the same remote uses server-side relocation without re-uploading.
- **Multi-Cloud Clipboard & Transfer Manager**: Copy or cut single items or multi-selected batches across providers, monitor live combined speeds, percentages, and ETAs in the floating Transfer Manager (up to 4 concurrent transfers with automatic queueing), and cancel or retry individual jobs anytime.

### 3. 🔄 Every Type of Backup & Sync (Local → Remote, Reverse Pull & True Two-Way Mirror)
UnifyCloud replaces fragile single-purpose sync tools with **3 directions**, **3 sync engines**, and **8 schedule options** targeting any cloud, Crypt vault, or external Device Disk:
- **Incremental Backup (`Local → Remote`, `copy`)**: Uploads only new and modified files—**files deleted locally are NEVER deleted at the destination**. Ideal for camera rolls, receipts, ransomware-safe archives, and freeing up phone storage safely.
- **1:1 Mirror Sync (`Local → Remote`, `sync`)**: Keeps the destination an exact mirror of your local folder so local cleanups propagate automatically.
- **Reverse Pull & Reverse Mirror (`Remote → Local`, `copy` or `sync`)**: Pull new/modified files down from any cloud (or even a **read-only SD card / USB archive**) into a local folder, or keep an exact offline local mirror of a remote folder.
- **True Two-Way Mirror (`bisync`)**: Real bidirectional synchronization across Linux, Windows, macOS, and Android. The first run safely merges both folders without deleting files; subsequent runs mirror edits, additions, and deletions in both directions—automatically keeping the newer version and preserving the older edit as a numbered conflict copy if both sides change at once.
- **Flexible Schedules Including Daily at a Set Time**: Choose **Manual**, **15m**, **30m**, **1h**, **6h**, **12h**, **Daily (24h)**, or **Daily at a set time** (24-hour clock picker, e.g., `22:00` every night), trigger **Sync All** with one click, track live file counts (`done/total files`) and **Desktop Tray sync status**, and rely on automatic startup self-healing if the app restarts mid-sync.

### 4. 🔒 Zero-Knowledge Client-Side AES-256 Crypt Vaults on Any Cloud
Turn untrusted public cloud storage into private, zero-knowledge storage—without paying extra for an encrypted cloud provider:
- **Full Content & Metadata Encryption**: Encrypts file contents (**AES-256-CTR + Poly1305**), file names, and directory names on your device before a single byte leaves for Google Drive, OneDrive, Dropbox, S3, or a USB drive.
- **One-Click Vault Creation**: Open any cloud card's menu on **Home** and tap **Create Encrypted Vault here...** to wrap that remote in an encrypted vault immediately.
- **Zero Lock-In (Standard Rclone Crypt)**: 100% compatible with the official Rclone CLI so you can always mount or decrypt your vault anywhere using your master password and salt.
- **Zero-Leak Vault Previews**: Decrypted files opened from a Crypt vault are isolated in a private `0700` ephemeral temp folder—strictly separated from regular cloud previews—and **automatically wiped on App Lock, startup, and exit**.

### 5. 🖥️ Dual-Pane Commander Mode & Power-User Explorer
Built for serious file management on desktops, foldables, tablets, and phones:
- **Side-by-Side Dual-Pane Commander**: Browse two different clouds, Crypt vaults, or physical drives side by side on wide screens (`>= 900px`), drag and drop directly across panes or into subfolders, and use the bottom **F5 Copy / F6 Move / F7 New Folder / F8 Delete** Commander bar.
- **Unified File & Folder Uploads**: Multi-select files or upload entire nested directory trees while preserving folder structure.
- **Multi-Selection, Customizable Touch Gestures & Pinned Favorites**: Batch-download, copy, cut, transfer, or delete; customize mobile long-press behavior (*Select*, *Move/Drag*, *Actions menu*, or *Cut*); pin frequently used files or folders to the **Home** screen for one-tap access; and generate native public share links (Google Drive, Dropbox, Nextcloud).

### 6. 💾 Auto-Discovered Device Disks (Internal, USB, SD Cards, SSDs & HDDs)
UnifyCloud automatically discovers mounted physical and removable storage across **Linux, Windows, macOS, and Android** with zero manual setup:
- View every internal drive, USB stick, microSD card, external SSD, and HDD right on **Home** and inside the Explorer **Disk Chooser** with hardware-kind badges and real-time free/total capacity bars.
- Browse, open locally with **zero copying**, include in **Global Search**, drag-and-drop straight to/from clouds, or target directly in **Backup & Sync** rules (with automatic unplugged and read-only safety checks).
- Keeps clutter away by hiding read-only and OS system partitions by default—with a **Show read-only & system disks** toggle in Settings when you need them.

### 7. 🚀 Instant Cloud Browsing (Warm Engine Cache & Speculative Prefetching)
Cloud drives shouldn't feel slow:
- **RAM-Only LRU Directory Cache**: Caches up to 250 visited directories in volatile memory using **Stale-While-Revalidate (SWR)** so revisiting folders opens instantaneously while silently refreshing in the background.
- **Warm Go Fs Cache & Priority FFI Pool**: Keeps backend handles warm in Go and schedules FFI operations across a priority 3-worker pool (`foreground` > `hover` > `prefetch`) so clicks always win over background tasks.
- **Speculative Subfolder & Desktop Hover Prefetching**: Preloads subfolders ahead of time (including ~120 ms pointer-hover preloading on desktop) with configurable **Off / Balanced / Aggressive** modes and automatic API rate-limit cooldown protection.

### 8. 🛡️ Zero-Plaintext In-RAM Security, Hardened App Lock & Managed Preview Cache
- **Zero Plaintext on Disk**: OAuth tokens, passwords, and S3 keys stay encrypted in your OS Keystore/Keychain (Android Keystore, Apple Keychain, Linux Secret Service, Windows DPAPI) and are injected strictly into Go RAM—UnifyCloud never writes plaintext `rclone.conf` files to disk.
- **Hardened App Lock**: 6-digit PIN hashed with salted **PBKDF2-HMAC-SHA256** (100,000 iterations) + **Biometrics**, **persisted brute-force exponential lockout** (5 attempts ➔ 30s to 15m cooldown surviving app restarts), background & foreground inactivity auto-lock, notification tap gating, and Android **`FLAG_SECURE`** screenshot/Recents blocking while locked.
- **Configurable Preview Cache Policy**: Automatically prune opened remote file previews by **Cache size** (LRU, `25–10240 MB`, default `250 MB`) or **Time period** (TTL, `1–720 hours`, default `1 day`), or clear cached previews in one tap.
- **Privacy-First GitLab Bug Reporting**: Optional one-click **Report Issue** preview dialog automatically strips tokens, passwords, salts, auth headers, URL credentials, and local OS usernames before opening a pre-filled GitLab issue.

### 9. ✨ Native Desktop & Mobile Integration, 4 Themes & 6 Languages
- **Always-Ready Background Execution**: Desktop **System Tray** with live transfer **and** sync status, `--background` / `--minimized` startup flags, Linux **XDG Autostart**, Android **Foreground Service**, and granular cross-platform OS notifications (**Transfers**, **Sync & Backup**, **Auth-Expired**, and **Errors**).
- **4 Material 3 Color Themes**: **UnifyCloud Logo** *(lavender, sky blue & gold)*, **COSMIC DE** *(orange & obsidian black)*, **Follow Phone** *(Material You dynamic wallpaper colors)*, and **Classic Blue**—each in System, Light, or Dark mode.
- **Collapsible Desktop Sidebar & 6 Languages**: Smooth collapsible desktop navigation rail with individually toggleable quick shortcuts (*Global search*, *Add Cloud*, *Dual-Pane Commander Mode*, *Settings*), localized in **English, Italian, French, Polish, Spanish, and Arabic** (or System default).

---

## 📖 User Guide & Wiki Documentation

Follow the quick-start workflow below—each step links directly to the complete guide in [`docs/wiki/`](docs/wiki/) and on the live **[GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/home)**:

### Step 1 — Install UnifyCloud
Grab the native release for your platform (Android via F-Droid or split/universal APK, Linux via `.flatpak` bundle / Flathub / `.tar.gz`, Windows via per-user `.exe` installer or portable `.zip` with SHA-256 checksums, macOS `.dmg`, or iOS) and optionally configure Desktop System Tray & Linux XDG Autostart:
- 📦 **[Installation & Build Guide](docs/wiki/Installation-Guide.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide))
  - Covers [Android permissions & battery optimization](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#1-android-mobile--tablet), [Linux Flatpak & native installs](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#2-linux-desktop), [Windows Installer & SHA-256 verification](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#3-windows-desktop), [macOS & iOS](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#4-macos--ios), [Desktop Tray & Autostart](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#5-desktop-system-integration-tray--autostart), and [Building from Source](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#6-building-from-source-developer-guide).

### Step 2 — Connect Your Clouds, Device Disks & Encrypted Vaults
Open **Home** ➔ tap **Connect New Cloud** to add Google Drive, OneDrive, Dropbox, Nextcloud/WebDAV, SFTP, Amazon S3, Local Disk, or an **AES-256 Crypt Vault**. Your physical **Device Disks** (internal storage, USB drives, SD cards, SSDs, HDDs) appear automatically on Home with zero setup:
- ☁️ **[Configuring Drives & Device Disks](docs/wiki/Configuring-Drives.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/Configuring-Drives))
- 🔑 **[OAuth 2.0 Setup Guide](docs/wiki/OAuth-Setup-Guide.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/OAuth-Setup-Guide)) — *Want 100% dedicated API bandwidth with zero Google/Microsoft throttling? Follow this step-by-step guide to register your own Personal Client ID & Secret.*

### Step 3 — Explore, Search Globally & Transfer Drive-to-Drive
- Tap **Search** on Home (or toggle **Global search** inside Explorer) to search across all clouds and Device Disks at once with glob patterns (`*.pdf`), file type, size, and depth filters.
- Switch on **Dual-Pane Commander Mode** on wide screens to drag and drop directly between any two clouds or USB drives, or use **Copy / Cut ➔ Paste here** for zero-temp-disk cloud-to-cloud streaming.
- Customize **Preload subfolders** (`Off` / `Balanced` / `Aggressive`), **Preview Cache Policy**, **4 Material 3 Themes**, **Sidebar Quick Shortcuts**, **Notifications**, and **Long-press gestures** in **Settings**.
- 📁 **[File Management, Global Search & Transfers](docs/wiki/File-Management-and-Transfers.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/File-Management-and-Transfers))

### Step 4 — Automate Your Backups & Two-Way Sync
Open the **Sync** tab ➔ tap **New Rule** to set up **Local → Remote** (Incremental Backup or 1:1 Mirror), **Remote → Local** (Reverse Pull or Reverse Mirror), or **Two-Way Mirror (`bisync`)** between any local folder and any connected cloud, Crypt vault, or mounted Device Disk—on demand, on an interval, or **Daily at a set time**:
- 🔄 **[Setting Up Sync & Backups](docs/wiki/Setting-up-Sync.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/Setting-up-Sync))

### Step 5 — Harden Security & Privacy
Enable **App Lock** (6-digit PIN + Biometrics + brute-force lockout + auto-lock + Android `FLAG_SECURE`), review how UnifyCloud keeps credentials exclusively in Go RAM, understand **isolated Crypt vault previews**, and see how in-app **Report Issue** redacts secrets automatically:
- 🛡️ **[Security, Privacy & App Lock](docs/wiki/Security-and-App-Lock.md)** · ([GitLab Wiki](https://gitlab.com/leonardobani/unifycloud/-/wikis/Security-and-App-Lock))

### Step 6 — Troubleshooting, FAQ & Complete Wiki Index
Hit an OAuth port conflict, Android background battery restriction, Flatpak mount permission, or `bisync` conflict copy? Everything is answered in the Wiki:

| Wiki Page | Local Doc | GitLab Wiki | What's Inside |
|---|---|---|---|
| **Wiki Home & Architecture** | [`home.md`](docs/wiki/home.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/home) | Full capability summary, system architecture diagram & links |
| **Installation & Build Guide** | [`Installation-Guide.md`](docs/wiki/Installation-Guide.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide) | End-user installs, tray/autostart, source builds & release script |
| **Configuring Drives** | [`Configuring-Drives.md`](docs/wiki/Configuring-Drives.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/Configuring-Drives) | All 8 storage providers, auto-discovered Device Disks & Crypt vaults |
| **OAuth 2.0 Setup Guide** | [`OAuth-Setup-Guide.md`](docs/wiki/OAuth-Setup-Guide.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/OAuth-Setup-Guide) | 3-tier OAuth model, custom Google/Microsoft/Dropbox keys & `--dart-define` |
| **Setting Up Sync** | [`Setting-up-Sync.md`](docs/wiki/Setting-up-Sync.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/Setting-up-Sync) | Backup, Mirror, Reverse Sync, Two-Way `bisync`, Device Disks & Daily Set-Time |
| **File Management & Transfers** | [`File-Management-and-Transfers.md`](docs/wiki/File-Management-and-Transfers.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/File-Management-and-Transfers) | Global Search, Prefetching, Commander Mode, Transfers, Cache Policy & Themes |
| **Security & App Lock** | [`Security-and-App-Lock.md`](docs/wiki/Security-and-App-Lock.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/Security-and-App-Lock) | Zero-plaintext RAM architecture, hardened App Lock, Crypt vaults & redacted bug reports |
| **Troubleshooting & FAQ** | [`Troubleshooting-and-FAQ.md`](docs/wiki/Troubleshooting-and-FAQ.md) | [Open on GitLab](https://gitlab.com/leonardobani/unifycloud/-/wikis/Troubleshooting-and-FAQ) | OAuth errors, Android/Linux/Flatpak/Windows tips, cache, lockout & FAQ |

---

## 📄 License

This project is free and open-source software licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see the [LICENSE](LICENSE) file for the full license text.

Copyright © 2026 [Leonardo Bani](https://leonardobani.dev).
