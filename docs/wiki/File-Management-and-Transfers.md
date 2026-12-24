# File Management, Search, QuickPeek & Transfers 📁⚡

UnifyCloud combines a fast, responsive multi-cloud file explorer with **Parallel Global Search**, **Zero-Full-Download File Thumbnails**, **In-App Photo & Video QuickPeek**, **Shared with me**, **Cloud Trash**, **In-App Cloud Links & OS Deep Links**, **Landscape-Aware Dual-Pane Commander Mode**, **direct cloud-to-cloud streaming**, **speculative folder prefetching**, **managed preview caching**, and a **7-section searchable Settings hub**.

---

## 🔍 Parallel Global Cross-Cloud & Cross-Drive Search

Unlike standard Google Drive or single-provider apps that trap your search inside one account, UnifyCloud scans **connected cloud accounts, Shared with me folders, client-side AES-256 Crypt vaults, and auto-discovered local/external Device Disks concurrently** (up to **8 drives in parallel**) in one unified view.

### How to Launch Global Search:
- Tap the **Search** icon in the **Home** screen AppBar.
- Click **Global search** in the **Desktop Sidebar Quick Shortcuts**.
- Inside the **File Explorer**, open the search bar and switch the scope toggle from **Current folder** to **Global search**.

### Default Global Search Scope (Configurable):
In **Settings ➔ Files & Exploration ➔ Default global search scope**, you control which categories and individual drives are included whenever you run a Global Search without a one-off override:
- **Category toggles**: **Clouds** *(ON by default)*, **Shared** *(ON by default)*, and **Local** *(OFF by default so cloud searches stay fast without traversing entire local OS disks unless wanted)*.
- **Per-drive custom overrides**: Individually include or exclude any specific cloud remote, Shared with me source, or Device Disk.

### Query Syntax & Filter Chips:
- **Substring, Glob Wildcards & Paths**:
  - Case-insensitive substring search (e.g., `invoice` or `quarterly report`).
  - Standard glob wildcards (`*`, `?`, `[...]`) such as `*.pdf`, `IMG_2026*.jpg`, or `report_202?.docx`.
  - Path-fragment matching when your query contains `/` (e.g., `2026/taxes`).
- **Multi-Drive Scope Picker**: Uses your **Default scope** automatically, or tap the drive scope chip to select any custom mix of **Cloud Accounts**, **Shared with me**, and **Device Disks** for the current query.
- **File Type Filter**: **All types**, **Documents**, **Images**, **Videos**, **Audio**, **Archives**, or **Custom (`.ext`)** (comma/space-separated extensions like `.pdf, .docx, .log`).
- **Size Filter**: **Any size**, **`< 1 MB`**, **`1–100 MB`**, **`> 100 MB`**, or **`> 1 GB`**.
- **Folder Depth Filter**: **Unlimited**, or **Max depth `1`, `2`, `3`, or `5`**.
- **Folders Chip**: Toggle whether matching directories appear alongside files.

### Parallel Streaming Results & Direct Actions:
- Powered by Go's asynchronous parallel search engine (`GetSearchStatusSince`), matches stream into the UI in real time with a live progress banner (`Scanning X drives in parallel… (N files, M folders)`), thumbnail previews, and a **Stop** button.
- Non-fatal issues on one remote (e.g., an offline server) surface cleanly as collapsible **Partial warnings** without stopping the scan on other drives.
- Act directly on any matched item: **Tap** to open (including in-app Photo/Video QuickPeek), tap **Open folder in Explorer** to jump to its parent directory, or open the **3-dots menu** to **Open**, **Copy**, **Cut**, or **Delete**.

---

## 🖼️ Zero-Full-Download File Thumbnails

UnifyCloud renders visual thumbnails ("miniatures") for **images, PDFs, Office documents, and videos** in both the File Explorer and Global Search—without ever downloading full multi-megabyte files:

- **Architecturally Bounded Bandwidth**:
  - Uses native cloud provider thumbnail APIs on supported clouds (Google Drive, OneDrive, Dropbox, Nextcloud).
  - Uses **64 KB EXIF header range reads** on protocols without thumbnail endpoints (Amazon S3, SFTP, generic WebDAV).
  - Enforces a hard **512 KB** upper bound on any remote thumbnail fetch and downsamples local images via `ResizeImage`.
  - Backed by a 2-tier cache (RAM LRU + bounded disk cache) with strict Crypt vault isolation and cancellable viewport concurrency.
- **3 Data-Saving Modes** (*Settings ➔ Storage, Downloads & Cache ➔ File thumbnails*):

| Mode | Behavior |
|---|---|
| **Wi-Fi & local only** *(Default)* | Loads lightweight previews (~15–30 KB) on unmetered Wi-Fi/Ethernet and for local/cached files; automatically pauses remote thumbnail fetches on cellular/metered data. |
| **Always** | Loads lightweight thumbnails on all connections, including mobile data. |
| **Off** | Shows crisp file-type icons only—zero thumbnail network traffic. |

---

## 🎬 In-App Photo & Video QuickPeek

Inspect photos and watch videos directly inside UnifyCloud without waiting for external apps or full downloads:

### Photo QuickPeek (Google Photos-Style Viewer):
- **Instant Full-Screen Viewing**: Swipe left/right across all photos in the current folder (or use prev/next arrow buttons on desktop), pinch-to-zoom, and **Rotate 90°**.
- **Image Quality Modes** (*Settings ➔ Files & Exploration ➔ QuickPeek image quality*):
  - **Full original** *(Default)*: Loads the full-resolution image immediately.
  - **Fast HD preview (Data Saver)**: Loads a fast ~1600 px server-side HD preview on supported clouds, upgrading automatically to the full original when you zoom past `1.8×` or tap **Load full resolution**.
- **Photo Details & Actions**: Open the **Photo details** bottom sheet to inspect resolution, source, path (with one-tap copy), size, modified date, owner (for shared photos), MIME format, and loaded quality (`Preview` / `Original`, plus an **`E2E Vault`** badge for Crypt photos). Also includes quick actions to download, share, copy to clipboard, open containing folder, or open in an external app.

### Video QuickPeek (Go HTTP Range Streaming):
- **Stream Without Full Download**: Plays cloud and encrypted Crypt vault videos directly inside UnifyCloud using an embedded, loopback-only tokenized Go HTTP range-streaming server (`StartMediaStream` / `StopMediaStream`) so seeking starts immediately without downloading the entire video file first.
- **Built-In Player Controls**: Play/pause, seek scrub bar with buffered indicator, **Playback speed**, **Loop video**, **Mute / Unmute**, duration & source label (`Live stream` / `Local` / `Cached`), plus one-tap fallback to open in your system media player if a codec is unsupported.

### Per-Type QuickPeek Controls:
Under **Settings ➔ Files & Exploration ➔ Built-in QuickPeek viewer**, toggle **Photos** and **Videos** chips independently (turn both off to always open media in external system apps).

---

## 🤝 Shared with Me, Cloud Trash & Section Switcher

### Responsive Drive Section Switcher:
Inside the File Explorer, a clean responsive section switcher lets you jump between up to 3 sections of the active cloud account in one tap:
- **Private**: Your own files and folders.
- **Shared**: Files and folders shared with you (**Google Drive**, **Microsoft OneDrive**, **Dropbox**, and **Nextcloud / ownCloud**).
- **Trash**: Deleted items in the cloud Recycle Bin (**Google Drive**, **Dropbox**, and **Nextcloud / ownCloud**).

### Working with Shared with Me:
- Browse shared folders and shortcuts alongside your own drives, complete with **`Shared by <owner>`** metadata and **`Viewer`** / **`Editor`** permission badges.
- **Copy to My Cloud**: Copy any shared file directly into any of your own connected cloud accounts and optional subfolder without downloading it to disk first.
- **Open in web app / browser** or **Download & open locally** directly from the context menu.

### Managing Cloud Trash:
- Browse trashed files and folders directly in Explorer (or launch Trash straight from a cloud card on **Home**).
- **Restore**: Recover individual trashed items back to your drive with one tap.
- **Delete permanently** or **Empty Trash**: Permanently purge individual items or empty the entire Trash (with confirmation dialogs).
- *(Note: On Dropbox, deleted files are automatically purged after Dropbox's retention window; UnifyCloud displays this note and lets you restore individual deleted files directly.)*

---

## 🌐 In-App Cloud Links, Deep Links & Native Web Apps

### Opening Cloud Links Directly in UnifyCloud:
Have a link to a **Google Drive**, **OneDrive / SharePoint**, **Dropbox**, or connected **Nextcloud** file or folder? Open it right inside UnifyCloud:
1. **Home AppBar ➔ Open cloud link**: Tap the link icon on Home, paste any cloud URL (or tap **Paste**), leave Account on **Auto-detect** (or pick a specific account), and UnifyCloud resolves the item natively.
2. **OS Deep Links & Share Intents**: Open cloud links straight into UnifyCloud via Android `ACTION_VIEW` / `ACTION_SEND` share menus, Linux `GApplication::open` (with single-instance forwarding), or desktop CLI URL arguments.
3. **Resolved Item Sheet**: For folders, jump straight into File Explorer; for files, choose **QuickPeek**, **Open in web app**, **Open locally**, **Copy to My Cloud**, or open in your default browser.

### 3-Way Native Web Apps Setting & `.link.html` Support:
Control how Google Workspace (Docs, Sheets, Slides) and Microsoft Office (Word, Excel, PowerPoint) documents open under **Settings ➔ Files & Exploration ➔ Open in native web apps**:

| Mode | Behavior |
|---|---|
| **Cloud and local** *(Default)* | Opens eligible documents in Google Workspace / Microsoft 365 web apps on connected clouds, Shared with me, **AND** for downloaded/synced local cloud files & shortcuts (`.gdoc`, `.gsheet`, `.gslides`, etc.). |
| **Only cloud** | Opens in native web apps only on connected clouds and Shared with me; local files always open with local desktop/mobile apps. |
| **Off** | Never opens in web apps automatically; always downloads/exports and opens in local apps. |

- **Unexportable Google Workspace Items (`.link.html`)**: Google Workspace types that cannot be exported to binary files (such as Google Forms, Sites, or My Maps) are handled cleanly via `.link.html` web links so they open directly in your browser.
- You can always override the default on any item via **Open in web app** or **Download & open locally** in the context menu.

---

## 🧭 File Explorer Overview

### Key Navigation & Toolbar Tools:
- **Grouped Disk Chooser Dropdown**: Switch instantly between **Cloud Accounts** (with an **`AES-256`** badge on Crypt vaults), **Shared with me** sources, and auto-discovered **Device Disks** (Internal, USB, SD Card, SSD, HDD, with `Read-only` badges when applicable).
- **Interactive Breadcrumbs Bar**: Every folder segment (`MyGoogleDrive > Work > 2026_Reports`) is clickable to jump back up the path instantly.
- **Compact Adaptive Toolbar**: Secondary buttons collapse cleanly into an overflow menu on narrower screens while keeping **Search** and **Upload** one tap away.
- **Display Modes & Sorting**: Toggle between **List View** and **Grid View** (showing live thumbnails), and sort by **Name**, **Size**, or **Modification Date** (ascending or descending).
- **Auto-Refresh on Completion**: Open Explorer panes and Home storage quotas automatically refresh when transfers or sync jobs finish.
- **Manual Refresh & Pull-to-Refresh**: Swipe down on mobile or tap **Refresh folder** to force a fresh network listing bypassing the RAM cache.
- **Protected Back Navigation**: Pressing the system/Android **Back** button inside the Explorer progressively clears multi-selection, closes search mode, or navigates up to the parent folder instead of unexpectedly closing the app.

---

## ⚡ Instant Browsing: Warm Cache & Speculative Prefetching

Browsing cloud storage often feels sluggish because every folder click waits on remote API round-trips. UnifyCloud eliminates that lag with a multi-layer caching & prefetching architecture:

- **RAM-Only LRU Directory Cache**: Keeps up to **250 recently visited directories** (capped at 25,000 items) in volatile RAM using **Stale-While-Revalidate (SWR)**—revisited folders render immediately while silently revalidating in the background (and are never written to disk).
- **Warm Go Rclone Fs & OAuth Transport Cache + Priority 3-Worker FFI Pool**: Reuses initialized backend filesystem handles and OAuth HTTP transports in Go, prioritizing FFI calls (`foreground` > `hover` > `prefetch`) so user clicks always preempt background work.
- **Desktop Hover Prefetch**: Hovering your pointer over a folder tile for ~120 ms automatically prefetches that subfolder at elevated priority before you even click.
- **Automatic Rate-Limit Cooldown**: If a cloud API signals throttling, speculative prefetching automatically backs off for that remote.

Configure prefetching in **Settings ➔ Storage, Downloads & Cache ➔ Preload subfolders**:

| Mode | Behavior |
|---|---|
| **Off** | Loads folders only when you open them (visited folders still stay cached in RAM). |
| **Balanced** *(Default)* | Pre-warms remote roots, preloads visible subfolders (plus depth-2 on lean folders), and enables desktop hover prefetching. |
| **Aggressive** | Preloads deeper subfolder trees ahead of time for the fastest possible multi-level browsing. |

---

## 📌 Pinned Favorites (Home Screen Quick Access)

Pin frequently used files and folders to the **Pinned** card on your **Home** screen:

- **Pin / Unpin**: Open the **3-dots menu** (or desktop right-click context menu) on any file or folder and select **Pin to Home** / **Unpin from Home**.
- **One-Tap Access**:
  - **Tap a pinned folder** on Home to open it directly in the File Explorer.
  - **Tap a pinned file** to open it (in QuickPeek, native web app, or your system default app).
  - **Long-press a pinned file** to jump straight to its containing folder in Explorer.
- **Automatic Cleanup**: Unpin anytime with **`×`**; disconnecting a remote or clearing credentials cleans up associated favorites automatically.

---

## ⬆️ Unified Upload, Multi-Selection & Long-Press Gestures

### Unified Upload (Files & Folders):
Tapping **Upload** in the Explorer toolbar lets you pick:
1. **Upload file**: Multi-select files from your OS file picker into the current directory.
2. **Upload entire folder**: Recursively scans and uploads an entire directory tree preserving nested folders.

### Multi-Selection & Batch Operations:
1. Tap the **Multi-selection** checklist icon in the toolbar (or long-press when Long Press Action is set to **Select**).
2. Tap items to toggle selection, or use **Select all** / **Clear selection**.
3. Run batch actions: **Download selected**, **Copy selected / Cut selected**, **Copy / Move to opposite pane** (in Dual-Pane Mode), or **Delete selected** (respecting **Confirm before deleting**).

### Customizable Mobile Long-Press Action:
In **Settings ➔ Files & Exploration ➔ Long press action**, choose what touch long-pressing an item does:
- **Select** *(Default)*: Toggles multi-selection.
- **Move (Drag)**: Drag directly into a subfolder or opposite pane.
- **Actions menu**: Opens the full context menu.
- **Cut**: Cuts straight to the multi-cloud clipboard.

> [!TIP]
> On desktop with a mouse or trackpad, pointer drag-and-drop works into subfolders and across Dual-Pane windows regardless of the touch long-press setting, and right-clicking always opens the full context menu.

---

## 🖥️ Landscape-Aware Dual-Pane Commander Mode

Inspired by Midnight Commander and Total Commander, **Dual-Pane Commander Mode** adapts intelligently to desktops, foldables, tablets, and landscape phones with a safe **600 px** minimum width floor (never cramping narrow portrait screens):

```mermaid
flowchart LR
    subgraph LeftPane["Left Explorer Pane"]
        A["Google Drive<br>/Work/Projects/"]
    end

    subgraph CenterActions["Commander Action Bar"]
        B["F5 Copy ➔<br>F6 Move ➔<br>F7 New Folder<br>F8 Delete"]
    end

    subgraph RightPane["Right Explorer Pane"]
        C["Nextcloud / Crypt Vault / USB SSD<br>/Backups/"]
    end

    A <-->|"Direct Cross-Pane Drag & Drop"| C
    A --> B
    B --> C
```

Configure when Dual-Pane activates in **Settings ➔ Files & Exploration ➔ Dual-Pane Commander Mode** (or toggle quickly via the Explorer toolbar / Desktop Sidebar shortcut):

| Option | Behavior |
|---|---|
| **Landscape** *(Default)* | Automatically shows two side-by-side panes in landscape orientation (`width > height` and `width >= 600px`), and switches to single pane in portrait. |
| **Yes** | Shows two side-by-side panes whenever screen width is at least `600px` (portrait or landscape). |
| **No** | Always stays in single-pane explorer mode. |

- **Independent Dual Navigation**: Browse any two clouds, Shared folders, Crypt vaults, or Device Disks side by side.
- **Cross-Pane & Subfolder Drag-and-Drop**: Drag files or folders directly between panes or onto a subfolder tile to copy or move immediately.
- **Commander Action Bar**: Quick bottom buttons for **Copy**, **Move**, **New Folder**, and **Delete** targeting the opposite pane—plus direct **Copy to [Remote]** / **Move to [Remote]** context menu actions.

---

## ⚡ Direct Cloud-to-Cloud & Drive-to-Drive Transfers

Traditional cloud workflows force you to download a file from Cloud A to your local hard drive, wait, and re-upload it to Cloud B.

**UnifyCloud eliminates the temporary local disk bottleneck**:
- The embedded Go engine opens concurrent HTTP streaming pipes between source and destination backends.
- Data streams directly from Cloud A to Cloud B in memory chunks—or directly between a plugged-in USB/SD Device Disk and an encrypted cloud vault.
- Within the same remote, renames and moves use native server-side `MoveItem` for instant relocation without re-uploading.

### How to Copy or Move Across Clouds:
1. Open the source cloud, Shared folder, or Device Disk and select one or more files/folders.
2. Choose **Copy** or **Cut** (a floating clipboard banner displays your queued items).
3. Navigate to any destination folder on any other cloud, Crypt vault, or Device Disk.
4. Click **Paste here** to launch the direct streaming transfer—open panes and quotas refresh automatically when done!

---

## 📈 Transfer Manager, Notifications & Error Reporting

### Real-Time Transfer Queue:
- **Automatic Concurrency Queue**: Runs up to **4 simultaneous active transfers** and automatically queues excess items until a worker slot frees up.
- **Floating Transfer Pill & Sheet**: Tap the floating transfer pill to open the **Transfer Manager** showing **Active Transfers** (live speed, transferred bytes, percentage, dynamic ETA), **Queued**, **Completed**, and **Failed** jobs, with per-job **Cancel**, **Retry**, and **Clear completed** actions.
- **Desktop System Tray Integration**: Active transfer counts and combined speeds appear live in the System Tray tooltip and context menu alongside active sync jobs.

### Cross-Platform Notifications & Error Reporting:
Under **Settings ➔ Notifications**, control native OS notifications (Android, iOS, Linux, macOS, Windows) individually:
- **Transfer notifications**: Ongoing progress and completion summaries for uploads/downloads.
- **Sync & backup notifications**: Ongoing progress and completion summaries for manual and scheduled sync rules.
- **Error & bug report alerts**: Critical failure notifications (and **Sign-in expired** alerts when an OAuth token is revoked).
- **Report Issue on GitLab**: Failed transfers, inline error boxes, and critical error notifications include a **Report Issue** action that opens a preview dialog with automatically redacted diagnostics before opening a pre-filled GitLab issue.

---

## 🔗 Public Share Links, File Opening & Preview Cache Policy

### Creating Public Share Links:
For supported backends (Google Drive, Dropbox, Nextcloud):
1. Open the context menu (`...` or right-click) on a file or folder and tap **Create shareable link**.
2. Copy the generated public read-only link in one tap.

### Downloading Files to Local Disk:
- Choose **Download** from the context menu (or batch-download in multi-selection mode).
- Files save to your OS Downloads directory, or to a custom path configured under **Settings ➔ Storage, Downloads & Cache ➔ Default Download Folder**.

### Opening Files with Native System Apps:
- **Local & Device Disk Files**: Open directly in place with your OS default app (**zero copying**).
- **Remote Cloud Files**: UnifyCloud downloads the file into a managed local preview cache (using SHA-256 path hashing so identical filenames in different folders never collide, and validating size + modification time so stale copies re-download automatically). If downloading takes longer than 150 ms, a **cancelable progress dialog** appears so you can abort cleanly anytime.

### Preview Cache Policy:
Manage cached remote previews in **Settings ➔ Storage, Downloads & Cache ➔ Preview Cache Policy**:
- **Cache size (LRU)** *(Default)*: Automatically removes the oldest cached previews whenever total cache size exceeds your chosen cap (**50 MB**, **100 MB**, **250 MB** default, **500 MB**, **1 GB**, **2 GB**, or **Custom** `25–10240 MB`).
- **Time period (TTL)**: Automatically deletes cached previews older than your chosen duration (**1 hour**, **6 hours**, **1 day** default, **3 days**, **7 days**, **30 days**, or **Custom** `1–720 hours`).
- **Clear cache**: Wipes the regular preview cache and RAM thumbnail cache immediately in one tap.

> [!IMPORTANT]
> **Crypt Vault Isolation**: Decrypted previews opened from an AES-256 Crypt vault are **never** stored in the regular preview cache. They live in a private `0700` ephemeral temp folder and are automatically wiped whenever App Lock engages, on startup, and on clean app exit.

---

## ⚙️ 7-Section Searchable Settings, Quick Guide & Themes

### Redesigned 7-Section Settings Hub + Live Search:
Settings adapts automatically between a **desktop master-detail sidebar** and a **mobile category hub**, with an instant **live multi-token search bar** at the top to jump straight to any preference across all 7 categories:
1. **Appearance & Theme** — Theme mode, 4 color palettes, Language.
2. **Files & Exploration** — Hidden files, Read-only/system mounts, Confirm delete, Native web apps, QuickPeek viewer & quality, Default global search scope, Dual-Pane Commander Mode, Sidebar Quick Shortcuts, Long press action.
3. **Storage, Downloads & Cache** — Default Download Folder, Preload subfolders, File thumbnails, Preview Cache Policy.
4. **Notifications** — Transfer, Sync & backup, and Error alerts.
5. **Desktop & System** *(Desktop only)* — Cross-platform Autostart on Boot & Minimize to System Tray.
6. **Security & Encryption** — App Lock (PIN, Biometrics, Auto Lock), Sync Cloud Accounts, Clear All Credentials.
7. **About UnifyCloud** — **Quick Setup & Guide**, version & build method, Website/Wiki/GitLab links, **Feedback & Help** email dialog (GitLab Service Desk — no GitLab account needed!), and **Donate** dialog (Ko-fi & Liberapay).

### Interactive 4-Page Quick Guide:
New users are greeted by an interactive **Quick Setup & Guide** wizard covering language, unified browsing/QuickPeek/web apps, storage/cache/thumbnails, notifications/desktop/security, and support—replayable anytime from **Settings ➔ About UnifyCloud ➔ Quick Setup & Guide**.

### 4 Material 3 Color Palettes:
Under **Settings ➔ Appearance & Theme**, combine **System / Light / Dark** mode with any of 4 visual themes:
1. **UnifyCloud** *(Default)*: Lavender, sky blue & gold palette derived from the UnifyCloud logo.
2. **Cosmic**: High-contrast orange & obsidian black palette inspired by COSMIC Desktop.
3. **Follow Device**: Dynamic Material You colors automatically extracted from your device wallpaper / OS accent color.
4. **Classic Blue**: Original modern cloud blue & teal palette.

### Collapsible Desktop Sidebar & Quick Shortcuts:
On desktop and wide screens (`> 768px`), the left navigation sidebar features a smooth animated **Collapse / Expand sidebar** toggle at the bottom plus individually toggleable **Sidebar Quick Shortcuts** (*Settings ➔ Files & Exploration ➔ Sidebar Quick Shortcuts*): **Global search**, **Add Cloud**, **Dual-Pane Commander Mode**, and **Settings**.
