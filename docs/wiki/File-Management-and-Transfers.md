# File Management, Global Search & Transfers 📁⚡

UnifyCloud combines a fast, responsive multi-cloud file explorer with **Global Cross-Cloud Search**, **Dual-Pane Commander Mode**, **direct cloud-to-cloud streaming**, **speculative folder prefetching**, **managed preview caching**, and **persistent cross-platform notifications**.

---

## 🔍 Global Cross-Cloud & Cross-Drive Search

Unlike standard Google Drive or single-provider apps that trap your search inside one account, UnifyCloud searches **all of your connected cloud accounts, client-side AES-256 Crypt vaults, AND auto-discovered local/external Device Disks at the same time** in one unified view.

### How to Launch Global Search:
- Tap the **Search** icon in the **Home** screen AppBar.
- Click **Global search** in the **Desktop Sidebar Quick Shortcuts**.
- Inside the **File Explorer**, open the search bar and switch the scope toggle from **Current folder** to **Global search**.

### Query Syntax & Filter Chips:
- **Substring, Glob Wildcards & Paths**:
  - Case-insensitive substring search (e.g., `invoice` or `quarterly report`).
  - Standard glob wildcards (`*`, `?`, `[...]`) such as `*.pdf`, `IMG_2026*.jpg`, or `report_202?.docx`.
  - Path-fragment matching when your query contains `/` (e.g., `2026/taxes`).
- **Multi-Drive Scope Picker**: Search **All drives** by default, or tap the drive scope chip to pick any exact combination of **Cloud Accounts** and **Device Disks**.
- **File Type Filter**: Filter by **All types**, **Documents**, **Images**, **Videos**, **Audio**, **Archives**, or **Custom (`.ext`)** (enter comma/space-separated extensions like `.pdf, .docx, .log`).
- **Size Filter**: **Any size**, **`< 1 MB`**, **`1–100 MB`**, **`> 100 MB`**, or **`> 1 GB`**.
- **Folder Depth Filter**: **Unlimited**, or limit traversal to **Max depth `1`, `2`, `3`, or `5`** for fast shallow scans.
- **Folders Chip**: Toggle whether matching directories appear alongside files.

### Streaming Results & Direct Actions:
- Powered by Go's asynchronous incremental search engine (`GetSearchStatusSince`), matches stream into the UI in real time with a live progress bar (`Scanning <drive> • X files, Y folders`) and a **Stop** button to halt anytime.
- Non-fatal issues on one remote (e.g., an offline server) surface cleanly as collapsible **Partial warnings** without stopping the scan on your other drives.
- Act directly on any matched item:
  - **Tap a file** to open it with your native OS app (or tap a folder to jump inside it).
  - Tap the **Open folder in Explorer** button to jump straight to the file's containing directory on its source drive.
  - Open the **3-dots menu** to **Open**, **Open folder in Explorer**, **Copy**, **Cut** (to the multi-cloud clipboard for direct cross-cloud transfer), or **Delete**.

---

## 🧭 File Explorer Overview

When you tap **Explore Files** on any cloud account or Device Disk card on **Home**, UnifyCloud opens the **File Explorer**:

### Key Navigation & Toolbar Tools:
- **Grouped Disk Chooser Dropdown**: Switch instantly between **Cloud Accounts** (with an **`AES-256`** badge on Crypt vaults) and auto-discovered **Device Disks** (Internal, USB, SD Card, SSD, HDD, with `Read-only` badges when applicable).
- **Interactive Breadcrumbs Bar**: Every folder segment (`MyGoogleDrive > Work > 2026_Reports`) is clickable to jump back up the path instantly.
- **Compact Adaptive Toolbar**: On narrower viewports or dual-pane windows, secondary buttons collapse cleanly into an overflow menu while keeping **Search** and **Upload** immediately accessible.
- **Display Modes & Sorting**: Switch between **List View** and **Grid View**, and sort by **Name**, **Size**, or **Modification Date** (ascending or descending).
- **Current Folder Instant Filter vs. Global Search**: Filter the active folder instantaneously in memory, or flip one chip to launch a cross-cloud **Global search**.
- **Manual Refresh & Pull-to-Refresh**: Swipe down on mobile or tap **Refresh folder** to force a fresh network listing bypassing the RAM cache.
- **Protected Back Navigation**: Pressing the system/Android **Back** button inside the Explorer progressively clears multi-selection, closes search mode, or navigates up to the parent folder instead of unexpectedly closing the app.

---

## ⚡ Instant Browsing: Warm Cache & Speculative Prefetching

Browsing cloud storage often feels sluggish because every folder click waits on remote API round-trips. UnifyCloud eliminates that lag with a multi-layer caching & prefetching architecture:

- **RAM-Only LRU Directory Cache**: Keeps up to **250 recently visited directories** (capped at 25,000 items) in volatile RAM using **Stale-While-Revalidate (SWR)**—revisited folders render immediately while silently revalidating in the background (and are never written to disk).
- **Warm Go Rclone Fs Cache & Priority 3-Worker FFI Pool**: Reuses initialized backend filesystem handles in Go and prioritizes FFI calls (`foreground` > `hover` > `prefetch`) so user clicks always preempt background work.
- **Desktop Hover Prefetch**: Hovering your pointer over a folder tile for ~120 ms automatically prefetches that subfolder at elevated priority before you even click.
- **Automatic Rate-Limit Cooldown**: If a cloud API signals throttling, speculative prefetching automatically backs off for that remote.

Configure your preferred prefetching level in **Settings ➔ Files & Exploration ➔ Preload subfolders**:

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
  - **Tap a pinned file** to open it with your device's default system app.
  - **Long-press a pinned file** to jump straight to its containing folder in Explorer.
- **Automatic Cleanup**: Unpin anytime with the **`×`** button; disconnecting a remote or clearing credentials cleans up associated favorites automatically.

---

## ⬆️ Unified Upload (Files & Folders)

Tapping **Upload** in the Explorer toolbar opens a unified upload dialog:

1. **Upload file**: Opens the system file picker with multi-file selection and queues all chosen files into the current remote directory.
2. **Upload entire folder**: Opens the system directory picker and recursively scans and queues the entire folder while preserving its nested directory structure.

---

## ✅ Multi-Selection & Batch Operations

1. Tap the **Multi-selection** checklist button in the toolbar (or long-press an item when Long Press Action is set to **Select**).
2. Tap items to select/deselect, or use **Select all** / **Clear selection**.
3. Run batch actions across your selection:
   - **Download selected** (saves selected files to your configured download folder)
   - **Copy selected / Cut selected** (loads the multi-cloud clipboard)
   - **Copy / Move to opposite pane** (when Dual-Pane Commander Mode is active)
   - **Delete selected** (respecting **Confirm before deleting** in Settings)

---

## 👆 Customizable Long-Press & Drag-and-Drop

In **Settings ➔ Files & Exploration ➔ Long press action**, customize what touch long-pressing an item does on mobile/tablets:

| Long-Press Mode | Behavior |
|---|---|
| **Select** *(Default)* | Toggles multi-selection for the item. |
| **Move (Drag)** | Lets you drag the item directly into a subfolder or across to the opposite pane in Dual-Pane Mode. |
| **Actions menu** | Opens the full item context menu (open, download, pin, share, copy/cut, rename, copy path, info, delete). |
| **Cut** | Cuts the item directly to the multi-cloud clipboard for paste-moving elsewhere. |

> [!TIP]
> On desktop with a mouse or trackpad, pointer drag-and-drop works seamlessly into subfolders and across Dual-Pane windows regardless of the touch long-press setting, and right-clicking always opens the full context menu.

---

## 🖥️ Dual-Pane Commander Mode (Desktop & Tablets)

Inspired by Midnight Commander and Total Commander, **Dual-Pane Commander Mode** activates on wide screens (`>= 900px`) whenever toggled on (via the Explorer toolbar, Desktop Sidebar shortcut, or **Settings ➔ Files & Exploration**):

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

- **Independent Dual Navigation**: Open any two clouds, Crypt vaults, or Device Disks side by side.
- **Cross-Pane & Subfolder Drag-and-Drop**: Drag files or folders directly between panes or onto a subfolder tile to copy or move immediately.
- **Commander Action Bar**: Quick bottom buttons for **Copy**, **Move**, **New Folder**, and **Delete** targeting the opposite pane—plus direct **Copy to [Remote]** / **Move to [Remote]** items in the context menu.

---

## ⚡ Direct Cloud-to-Cloud & Drive-to-Drive Transfers

Traditional cloud workflows force you to download a file from Cloud A to your local hard drive, wait, and re-upload it to Cloud B.

**UnifyCloud eliminates the temporary local disk bottleneck**:
- The embedded Go engine opens concurrent HTTP streaming pipes between the source and destination backends.
- Data streams directly from Cloud A to Cloud B in memory chunks—or directly between a plugged-in USB/SD Device Disk and an encrypted cloud vault.
- Within the same remote, renames and moves use native server-side `MoveItem` for instant relocation without re-uploading.

### How to Copy or Move Across Clouds:
1. Open the source cloud or Device Disk and select one or more files/folders (via context menu or multi-selection).
2. Choose **Copy** or **Cut**. A floating clipboard banner displays your queued items.
3. Navigate to any destination folder on any other cloud, Crypt vault, or Device Disk.
4. Click **Paste here** to launch the direct streaming transfer!

---

## 📈 Transfer Manager, Notifications & Error Reporting

### Real-Time Transfer Queue:
- **Automatic Concurrency Queue**: UnifyCloud runs up to **4 simultaneous active transfers** and automatically queues excess items until a worker slot frees up.
- **Floating Transfer Pill & Sheet**: Tap the floating transfer pill to open the **Transfer Manager** showing **Active Transfers** (live speed, transferred bytes, percentage, dynamic ETA), **Queued**, **Completed**, and **Failed** jobs, with per-job **Cancel**, **Retry**, and **Clear completed** actions.
- **Desktop System Tray Integration**: Active transfer counts and combined speeds appear live in the System Tray tooltip and context menu alongside active sync jobs.

### Cross-Platform Notifications & One-Click Bug Reporting:
Under **Settings ➔ Notifications**, control native OS notifications (Android, iOS, Linux, macOS, Windows) individually:
- **Transfer notifications**: Ongoing progress and completion summaries for uploads/downloads.
- **Sync & backup notifications**: Ongoing progress and completion summaries for manual and scheduled sync rules.
- **Error & bug report alerts**: Critical failure notifications (and **Sign-in expired** alerts when an OAuth token is revoked).
- **Report Issue on GitLab**: Failed transfers, inline error boxes, and critical error notifications include a **Report Issue** action that opens a preview dialog with automatically redacted diagnostics (stripping tokens, passwords, salts, and local usernames) before opening a pre-filled GitLab issue.

---

## 🔗 Public Share Links, File Opening & Preview Cache Policy

### Creating Public Share Links:
For supported backends (Google Drive, Dropbox, Nextcloud):
1. Open the context menu (`...` or right-click) on a file or folder and tap **Create shareable link**.
2. Copy the generated public read-only link in one tap.

### Downloading Files to Local Disk:
- Choose **Download** from the context menu (or batch-download in multi-selection mode).
- Files save to your OS Downloads directory, or to a custom path configured under **Settings ➔ Files & Exploration ➔ Default Download Folder**.

### Opening Files with Native System Apps:
- **Local & Device Disk Files**: Open directly in place with your OS default app (**zero copying**).
- **Remote Cloud Files**: UnifyCloud downloads the file into a managed local preview cache (using SHA-256 path hashing so identical filenames in different folders never collide, and validating size + modification time so stale copies re-download automatically). If downloading takes longer than 150 ms, a **cancelable progress dialog** appears so you can abort cleanly at any time.

### Preview Cache Policy:
Manage cached remote previews in **Settings ➔ Files & Exploration ➔ Preview Cache Policy**:
- **Cache size (LRU)** *(Default)*: Automatically removes the oldest cached previews whenever total cache size exceeds your chosen cap (**50 MB**, **100 MB**, **250 MB** default, **500 MB**, **1 GB**, **2 GB**, or **Custom** `25–10240 MB`).
- **Time period (TTL)**: Automatically deletes cached previews older than your chosen duration (**1 hour**, **6 hours**, **1 day** default, **3 days**, **7 days**, **30 days**, or **Custom** `1–720 hours`).
- **Clear cache**: Wipe the regular preview cache immediately in one tap.

> [!IMPORTANT]
> **Crypt Vault Isolation**: Decrypted previews opened from an AES-256 Crypt vault are **never** stored in the regular preview cache. They are isolated in a private `0700` ephemeral temp folder and automatically wiped whenever App Lock engages, on startup, and on clean app exit.

---

## 🎨 Appearance Themes & Customizable Desktop Sidebar

### 4 Material 3 Color Palettes:
Under **Settings ➔ Appearance & Theme**, combine **System / Light / Dark** mode with any of 4 visual themes:
1. **UnifyCloud Logo** *(Default)*: Lavender, sky blue & gold palette derived from the UnifyCloud logo.
2. **COSMIC DE**: High-contrast orange & obsidian black palette inspired by COSMIC Desktop.
3. **Follow Phone**: Dynamic Material You colors automatically extracted from your device wallpaper / OS accent color.
4. **Classic Blue**: Original modern cloud blue & teal palette.

### Collapsible Desktop Sidebar & Quick Shortcuts:
On desktop and wide screens (`> 768px`), the left navigation sidebar features:
- A smooth animated **Collapse / Expand sidebar** toggle at the bottom.
- Customizable **Sidebar Quick Shortcuts** configured in **Settings ➔ Files & Exploration ➔ Sidebar Quick Shortcuts**, where you can individually enable or hide:
  - **Global search**
  - **Add Cloud**
  - **Dual-Pane Commander Mode**
  - **Settings**
