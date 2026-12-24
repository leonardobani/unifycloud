# Troubleshooting & Frequently Asked Questions (FAQ) ❓

This document covers solutions to common issues, platform-specific edge cases, and frequently asked questions when using **UnifyCloud**.

---

## 🔑 OAuth & Cloud Connection Issues

### 1. "Port 53682 is already in use by another process"
- **Cause**: UnifyCloud starts an ephemeral local loopback HTTP server on port `53682` to receive OAuth authorization codes from your browser. If a standalone Rclone CLI process, another cloud client, or a previous session occupies that port, binding fails.
- **Solution**:
  - Close any running Rclone CLI instances or hanging auth sessions.
  - On **Linux / macOS**:
    ```bash
    lsof -i :53682
    kill -9 <PID>
    ```
  - On **Windows**:
    ```cmd
    netstat -ano | findstr :53682
    taskkill /PID <PID> /F
    ```
  - If you use a **Personal Client ID** (Google Desktop app), UnifyCloud can automatically fall back to an available loopback port when `53682` is busy.

---

### 2. Why is "UnifyCloud (Official)" disabled ("Coming soon") for OneDrive or Dropbox?
- **Cause**: Built-in UnifyCloud Official OAuth credentials currently ship out of the box for **Google Drive**, while official OneDrive and Dropbox app registrations are still pending.
- **Solution**:
  - UnifyCloud automatically selects **Rclone (Fallback)** so you can sign in immediately with zero setup, OR you can follow the [OAuth 2.0 Setup Guide](OAuth-Setup-Guide) to register your own **Personal Client ID & Secret** for 100% dedicated quota.

---

### 3. Google: "Google hasn't verified this app"
- **Cause**: When using your own Personal Client ID in Google Cloud Console, Google labels personal projects in "Testing" mode with an unverified warning.
- **Solution**:
  - Click **Advanced** (bottom left) ➔ **Go to UnifyCloud Personal (unsafe)** ➔ check Google Drive access ➔ **Continue**.

---

### 4. Google: "Access blocked: This app's request is invalid" (Error 400)
- **Cause**:
  1. Your Gmail address was not added to **Test Users** on your Google Cloud OAuth consent screen.
  2. The **Google Drive API** was not enabled in your project.
- **Solution**:
  - In Google Cloud Console, go to **APIs & Services** ➔ **OAuth consent screen** ➔ **Test users** ➔ **+ Add Users** and add your exact email address.
  - Confirm **Google Drive API** is **Enabled** under **APIs & Services** ➔ **Library**.

---

### 5. Microsoft OneDrive: "AADSTS50011: The reply URL specified does not match"
- **Cause**: The Redirect URI in your Azure Portal App Registration does not match UnifyCloud's local callback.
- **Solution**:
  - Open [Azure Portal](https://portal.azure.com/) ➔ **App registrations** ➔ Your App ➔ **Authentication**.
  - Add the exact redirect URI `http://localhost:53682/` under **Web** or **Mobile and desktop applications**.

---

### 6. Cloud Provider HTTP Error 429 ("Too Many Requests")
- **Cause**: The cloud provider is throttling API requests—most commonly when using shared public Rclone keys or during aggressive prefetching / heavy concurrent scans.
- **Solution**:
  - Set up your own **Personal Client ID & Secret** following the [OAuth 2.0 Setup Guide](OAuth-Setup-Guide) for 100% dedicated API quota.
  - Set **Settings ➔ Storage, Downloads & Cache ➔ Preload subfolders** to **Balanced** or **Off** (UnifyCloud also automatically applies a rate-limit cooldown when throttling is detected).
  - UnifyCloud automatically limits active transfers to 4 concurrent jobs and queues excess transfers safely.

---

### 7. "Sign-in expired" Notification for a Connected Cloud
- **Cause**: Your cloud provider revoked or expired the OAuth refresh token (for example, after a password change, security review, or a Google Cloud personal project left in "Testing" mode whose tokens expire after 7 days).
- **Solution**:
  - Tap the notification (or open **Home**), disconnect the expired remote from its **3-dots menu**, and reconnect it via **Connect New Cloud**. Your files on the cloud server are never affected.

---

## 📱 Android-Specific Issues

### 1. Background transfers or sync pause when the screen turns off
- **Cause**: Android battery managers (Doze mode, OEM task killers) freeze background network sockets when the phone sleeps.
- **Solution**:
  1. Go to Android **Settings** ➔ **Apps** ➔ **UnifyCloud** ➔ **Battery**.
  2. Choose **Unrestricted** (or *"Don't optimize"*).
  3. Grant **Notifications** permission so UnifyCloud can display its Foreground Service progress notification.

---

### 2. Cannot see local files inside folders on Android
- **Cause**: Android 11+ hides non-media files until **All files access** (`MANAGE_EXTERNAL_STORAGE`) is granted.
- **Solution**:
  - Tap **Grant Access** on the in-app banner, or go to **Settings** ➔ **Apps** ➔ **Special app access** ➔ **All files access** ➔ Enable for **UnifyCloud**.

---

## 🐧 Linux & Flatpak Issues

### 1. "Secret Service / Keyring connection failed"
- **Cause**: UnifyCloud encrypts credentials via the FreeDesktop Secret Service API (`gnome-keyring`, `kwallet`, or `keepassxc`). On minimal tiling window managers (i3, Sway, Hyprland), the keyring daemon may not be installed or unlocked automatically.
- **Solution**:
  - Install and auto-unlock a Secret Service daemon at login:
    ```bash
    sudo apt install -y gnome-keyring libsecret-1-0 # Debian/Ubuntu
    sudo dnf install -y gnome-keyring libsecret     # Fedora
    sudo pacman -S gnome-keyring libsecret         # Arch
    ```

---

### 2. Flatpak cannot see external USB drives or custom mount points
- **Cause**: The Flatpak sandbox grants access to `home` and `/run/media` by default, while custom mount points like `/media` or `/mnt` sit outside the sandbox.
- **Solution**:
  ```bash
  flatpak override --user --filesystem=/media dev.leonardobani.unifycloud
  flatpak override --user --filesystem=/mnt dev.leonardobani.unifycloud
  ```
  Or grant those paths graphically with [Flatseal](https://flathub.org/apps/com.github.tchx84.Flatseal).

---

### 3. Flatpak "Autostart on Boot" fails or is denied
- **Cause**: Inside Flatpak, UnifyCloud requests autostart through the **XDG Desktop Background Portal** (`org.freedesktop.portal.Background`). If your desktop environment denied background permission or lacks `xdg-desktop-portal`, the request will fail.
- **Solution**:
  - Check your desktop's **Apps ➔ UnifyCloud ➔ Background activity / Autostart** permissions (e.g., GNOME Settings ➔ Apps ➔ UnifyCloud) or ensure `xdg-desktop-portal` + your DE backend (GTK/KDE/GNOME) are installed.

---

### 4. A physical disk or partition does not appear in "Device Disks" (or shows "Read-only")
- **Cause**: To keep your dashboard tidy, UnifyCloud hides read-only, non-editable, and OS system partitions by default.
- **Solution**:
  - Enable **Settings ➔ Files & Exploration ➔ Show read-only & system disks** to view all mounted volumes.
  - Volumes marked **`Read-only`** can be browsed, searched globally, and used as a **Remote → Local** sync source, but cannot be written to.

---

### 5. Closing the desktop window hides UnifyCloud instead of quitting
- **Cause**: **Minimize to System Tray** is enabled by default on Linux, Windows, and macOS so background transfers and scheduled sync rules continue uninterrupted.
- **Solution**:
  - Right-click the UnifyCloud tray icon and choose **Quit** to exit completely.
  - Or disable **Minimize to System Tray** in **Settings ➔ Desktop & System**.

---

## 🪟 Windows Desktop Issues

### 1. "VCRUNTIME140.dll is missing" or "MSVCP140.dll is missing"
- **Cause**: Required Visual C++ runtime libraries are missing on a stripped Windows installation (official UnifyCloud Windows releases bundle them).
- **Solution**:
  - Install the [Microsoft Visual C++ 2015–2022 Redistributable (x64)](https://aka.ms/vs/17/release/vc_redist.x64.exe).

---

## 🖼️ Thumbnails, QuickPeek, Trash, Links & Sync Questions

### 1. Thumbnails aren't loading on mobile data
- **Cause**: **Settings ➔ Storage, Downloads & Cache ➔ File thumbnails** defaults to **Wi-Fi & local only** to save cellular data.
- **Solution**: Switch it to **Always** if you want lightweight (~15–30 KB) thumbnails on mobile data, or **Off** to display icons only.

### 2. A video or photo won't play/render inside QuickPeek
- **Cause**: Some specialized media codecs or RAW image formats are not supported by the host OS's built-in QuickPeek decoder (on Linux, Video QuickPeek uses GStreamer plugins installed on your system).
- **Solution**: Tap **Open with system app** / **Download** right inside QuickPeek to hand off the file to your external media player (e.g., VLC or mpv), or disable **Photos** / **Videos** individually under **Settings ➔ Files & Exploration ➔ Built-in QuickPeek viewer**.

### 3. Why doesn't "Empty Trash" appear for Dropbox (or why isn't Trash shown for S3/SFTP/OneDrive)?
- **Explanation**: Cloud Trash is currently supported for **Google Drive**, **Dropbox**, and **Nextcloud / ownCloud**. On Dropbox, deleted items are automatically removed after Dropbox's retention period, so UnifyCloud lets you browse and **Restore** individual deleted files rather than manually emptying Trash.

### 4. Local or cloud Google Docs / Office files open in the browser instead of a local app (or vice versa)
- **Solution**: Adjust **Settings ➔ Files & Exploration ➔ Open in native web apps**:
  - **Cloud and local** *(default)*: Opens eligible documents in Google Workspace / Microsoft 365 web apps for both clouds and local downloaded/synced shortcuts (`.gdoc`, `.gsheet`, `.gslides`, etc.).
  - **Only cloud**: Uses native web apps only on clouds & Shared with me; local files open in local apps.
  - **Off**: Always downloads/exports and opens locally (except unexportable Google Workspace `.link.html` items like Forms/Sites, which open in your browser).

### 5. Why aren't my local Device Disks searched automatically in Global Search?
- **Cause**: By default, Global Search searches **Clouds** and **Shared with me** in parallel while leaving **Local** off so massive local disks don't slow down cloud searches.
- **Solution**: Go to **Settings ➔ Files & Exploration ➔ Default global search scope** to enable **Local** by default or set per-drive custom overrides—or pick any specific drive for a single search via the scope chip in Global Search.

### 6. Why did Two-Way Mirror (`bisync`) create a numbered copy of a file?
- **Cause**: The exact same file was modified on **both** your local device and the remote cloud/disk between sync runs.
- **Explanation**: Instead of silently destroying one of your edits, UnifyCloud keeps the newer version under the original filename and saves the older edit as a numbered conflict file so you can compare and merge safely.

### 7. How do I limit or clear cached file previews?
- Go to **Settings ➔ Storage, Downloads & Cache ➔ Preview Cache Policy**:
  - Choose **Cache size** (LRU eviction, `50 MB` to `2 GB`, or custom `25–10240 MB`; default `250 MB`) or **Time period** (TTL eviction, `1 hour` to `30 days`, or custom `1–720 hours`; default `1 day`).
  - Tap **Clear cache** to immediately empty regular previews and the RAM thumbnail cache.
  - *(Decrypted Crypt vault previews are never retained in the regular cache—they live in an isolated `0700` folder wiped automatically on App Lock, startup, and exit.)*

### 8. I entered the wrong App Lock PIN too many times and see a cooldown timer
- **Cause**: After **5 incorrect PIN attempts**, UnifyCloud enforces an exponential brute-force lockout (`30s`, `60s`, `120s`, ... up to `15 minutes`) persisted in encrypted storage.
- **Solution**: Wait for the countdown to finish (restarting the app will not reset the timer), or unlock immediately using **Biometrics** if enabled.

---

## 💬 Frequently Asked Questions (FAQ)

### What languages and visual themes does UnifyCloud support?
- **6 Languages**: **English**, **Italian**, **French**, **Polish**, **Spanish**, and **Arabic** (or automatic **System Default**) under **Settings ➔ Appearance & Theme ➔ Language**.
- **4 Color Themes** (in System, Light, or Dark mode): **UnifyCloud** *(default)*, **Cosmic**, **Follow Device** *(Material You dynamic colors)*, and **Classic Blue**.

### How do I find a specific setting quickly or replay the Quick Guide?
- Use the **Search settings...** bar at the top of the **Settings** screen for instant live multi-token search across all 7 categories.
- Replay the interactive 4-page setup tutorial anytime under **Settings ➔ About UnifyCloud ➔ Quick Setup & Guide**.

### How do I configure Dual-Pane Commander Mode, Sidebar Shortcuts, or Mobile Long-Press?
- **Dual-Pane Commander Mode**: Under **Settings ➔ Files & Exploration ➔ Dual-Pane Commander Mode**, choose **Landscape** *(default, activates automatically on 600 px+ landscape screens)*, **Yes** *(any 600 px+ screen)*, or **No** *(always single-pane)*.
- **Desktop Sidebar**: Go to **Settings ➔ Files & Exploration ➔ Sidebar Quick Shortcuts** to individually toggle **Global search**, **Add Cloud**, **Dual-Pane Commander Mode**, and **Settings**.
- **Mobile Long-Press**: Go to **Settings ➔ Files & Exploration ➔ Long press action** to choose between **Select** *(default)*, **Move (Drag)**, **Actions menu**, or **Cut**.

### Is UnifyCloud free and open-source?
**Yes.** UnifyCloud is licensed under the **GNU General Public License v3.0 (GPL-3.0)**—100% free to use, inspect, modify, and redistribute with no ads or paywalls. If you'd like to support independent development, open **Settings ➔ About UnifyCloud ➔ Donate** (Ko-fi or Liberapay).

### Does UnifyCloud collect any telemetry or track my files?
**No. Zero tracking, zero telemetry, zero analytics.** Every connection is direct between your device and your chosen storage provider—no middleman servers ever relay or inspect your data.

### Does UnifyCloud write my passwords or cloud tokens to disk?
**Never in plaintext.** Credentials are encrypted inside your OS Keystore/Keychain and injected exclusively into Go engine RAM while running.

### Can I access my Crypt Vault files using standard tools?
**Yes.** UnifyCloud's Crypt vaults are 100% compatible with official Rclone Crypt CLI (`rclone mount` / `rclone copy`) using your master password and salt.

### How do I report a bug or request a feature?
- **From an in-app error**: Tap **Report Issue** to open the **Report Issue on GitLab** preview dialog—it automatically strips tokens, passwords, salts, auth headers, and local OS usernames before opening a pre-filled issue.
- **By email (no GitLab account needed)**: Open **Settings ➔ About UnifyCloud ➔ Feedback & Help** to send a feature idea, support request, or bug report directly to our GitLab Service Desk.
- **Directly on GitLab**: Open an issue on our [GitLab Issue Tracker](https://gitlab.com/unifycloud-app/unifycloud/-/issues).
