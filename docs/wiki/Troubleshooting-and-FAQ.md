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

### 2. Google: "Google hasn't verified this app"
- **Cause**: When using your own Personal Client ID in Google Cloud Console, Google labels personal projects in "Testing" mode with an unverified warning.
- **Solution**:
  - Click **Advanced** (bottom left) ➔ **Go to UnifyCloud Personal (unsafe)** ➔ check Google Drive access ➔ **Continue**.

---

### 3. Google: "Access blocked: This app's request is invalid" (Error 400)
- **Cause**:
  1. Your Gmail address was not added to **Test Users** on your Google Cloud OAuth consent screen.
  2. The **Google Drive API** was not enabled in your project.
- **Solution**:
  - In Google Cloud Console, go to **APIs & Services** ➔ **OAuth consent screen** ➔ **Test users** ➔ **+ Add Users** and add your exact email address.
  - Confirm **Google Drive API** is **Enabled** under **APIs & Services** ➔ **Library**.

---

### 4. Microsoft OneDrive: "AADSTS50011: The reply URL specified does not match"
- **Cause**: The Redirect URI in your Azure Portal App Registration does not match UnifyCloud's local callback.
- **Solution**:
  - Open [Azure Portal](https://portal.azure.com/) ➔ **App registrations** ➔ Your App ➔ **Authentication**.
  - Add the exact redirect URI `http://localhost:53682/` under **Web** or **Mobile and desktop applications**.

---

### 5. Cloud Provider HTTP Error 429 ("Too Many Requests")
- **Cause**: The cloud provider is throttling API requests—most commonly when using shared public Rclone keys or during deep recursive scans / aggressive prefetching.
- **Solution**:
  - Set up your own **Personal Client ID & Secret** following the [OAuth 2.0 Setup Guide](OAuth-Setup-Guide) for 100% dedicated API quota.
  - Set **Settings ➔ Files & Exploration ➔ Preload subfolders** to **Balanced** or **Off** (UnifyCloud also automatically applies a rate-limit cooldown when throttling is detected).
  - UnifyCloud automatically limits active transfers to 4 concurrent jobs and queues excess transfers safely.

---

### 6. "Sign-in expired" Notification for a Connected Cloud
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

### 3. A physical disk or partition does not appear in "Device Disks" (or shows "Read-only")
- **Cause**: To keep your dashboard tidy, UnifyCloud hides read-only, non-editable, and OS system partitions by default.
- **Solution**:
  - Enable **Settings ➔ Files & Exploration ➔ Show read-only & system disks** to view all mounted volumes.
  - Volumes marked **`Read-only`** can be browsed, searched globally, and used as a **Remote → Local** sync source, but cannot be written to.

---

### 4. Closing the desktop window hides UnifyCloud instead of quitting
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

## 🔄 Sync, Cache & App Lock Questions

### 1. Why did Two-Way Mirror (`bisync`) create a numbered copy of a file?
- **Cause**: The exact same file was modified on **both** your local device and the remote cloud/disk between sync runs.
- **Explanation**: Instead of silently destroying one of your edits, UnifyCloud keeps the newer version under the original filename and saves the older edit as a numbered conflict file so you can compare and merge safely.

### 2. How do I limit or clear cached file previews?
- Go to **Settings ➔ Files & Exploration ➔ Preview Cache Policy**:
  - Choose **Cache size** (LRU eviction, `50 MB` to `2 GB`, or custom `25–10240 MB`; default `250 MB`) or **Time period** (TTL eviction, `1 hour` to `30 days`, or custom `1–720 hours`; default `1 day`).
  - Tap **Clear cache** to immediately empty regular previews.
  - *(Decrypted Crypt vault previews are never retained in the regular cache—they live in an isolated `0700` folder wiped automatically on App Lock, startup, and exit.)*

### 3. I entered the wrong App Lock PIN too many times and see a cooldown timer
- **Cause**: After **5 incorrect PIN attempts**, UnifyCloud enforces an exponential brute-force lockout (`30s`, `60s`, `120s`, ... up to `15 minutes`) persisted in encrypted storage.
- **Solution**: Wait for the countdown to finish (restarting the app will not reset the timer), or unlock immediately using **Biometrics** if enabled.

---

## 💬 Frequently Asked Questions (FAQ)

### What languages and visual themes does UnifyCloud support?
- **6 Languages**: **English**, **Italian**, **French**, **Polish**, **Spanish**, and **Arabic** (or automatic **System Default**) under **Settings ➔ Appearance & Theme ➔ Language**.
- **4 Color Themes** (in System, Light, or Dark mode): **UnifyCloud Logo** *(default)*, **COSMIC DE**, **Follow Phone** *(Material You dynamic colors)*, and **Classic Blue**.

### How do I customize Desktop Sidebar shortcuts or mobile long-press gestures?
- **Desktop Sidebar**: Go to **Settings ➔ Files & Exploration ➔ Sidebar Quick Shortcuts** to individually toggle **Global search**, **Add Cloud**, **Dual-Pane Commander Mode**, and **Settings**. Use the arrow button at the bottom of the sidebar to collapse/expand it anytime.
- **Mobile Long-Press**: Go to **Settings ➔ Files & Exploration ➔ Long press action** to choose between **Select** *(default)*, **Move (Drag)**, **Actions menu**, or **Cut**.

### Is UnifyCloud free and open-source?
**Yes.** UnifyCloud is licensed under the **GNU General Public License v3.0 (GPL-3.0)**—100% free to use, inspect, modify, and redistribute.

### Does UnifyCloud collect any telemetry or track my files?
**No. Zero tracking, zero telemetry, zero analytics.** Every connection is direct between your device and your chosen storage provider—no middleman servers ever relay or inspect your data.

### Does UnifyCloud write my passwords or cloud tokens to disk?
**Never in plaintext.** Credentials are encrypted inside your OS Keystore/Keychain and injected exclusively into Go engine RAM while running.

### Can I search across all my clouds and USB drives at once?
**Yes.** Tap the **Search** icon on Home, click **Global search** in the Desktop Sidebar, or switch to **Global search** inside the Explorer search bar to search across all connected cloud accounts, Crypt vaults, and Device Disks simultaneously with glob wildcards and type/size/depth filters.

### Can I transfer files directly between two different cloud providers?
**Yes.** UnifyCloud streams data directly between providers (or between a Device Disk and any cloud) in memory chunks without saving temporary copies on your local drive.

### Can I access my Crypt Vault files using standard tools?
**Yes.** UnifyCloud's Crypt vaults are 100% compatible with official Rclone Crypt CLI (`rclone mount` / `rclone copy`) using your master password and salt.

### How do I report a bug safely without leaking tokens or passwords?
Tap **Report Issue** on any in-app error box or critical error notification to open the **Report Issue on GitLab** preview dialog—it automatically strips tokens, passwords, salts, auth headers, and local OS usernames before opening a pre-filled issue. You can also open an issue manually on the [GitLab Issue Tracker](https://gitlab.com/unifycloud-app/unifycloud/-/issues).
