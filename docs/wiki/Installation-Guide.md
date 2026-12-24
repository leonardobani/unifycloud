# Installation & Build Guide 📦

This guide covers everything you need to know about installing **UnifyCloud** on your devices as an end user, as well as building it from source as a developer.

---

## 💻 Supported Platforms & System Requirements

UnifyCloud runs natively across desktop and mobile platforms:

| Platform | Minimum OS Version | Architectures | Distribution Formats |
|---|---|---|---|
| **Android** | Android 7.0 (API 24+) | `arm64-v8a`, `armeabi-v7a`, `x86_64` | Google Play, F-Droid, Standalone APK |
| **Linux** | Modern Distro (glibc 2.31+) | `x86_64` | Flatpak, Standalone Tarball |
| **Windows** | Windows 10 (64-bit) / Windows 11 | `x86_64` | Portable Zip, Installer |
| **macOS** | macOS 11 (Big Sur) or newer | Apple Silicon (`arm64`), Intel (`x86_64`) | `.dmg`, `.app` bundle |
| **iOS** | iOS 13.0 or newer | `arm64` | TestFlight, AltStore / Sideloadly |

---

## 1. 📱 Android (Mobile & Tablet)

### Option A: Install from F-Droid (Recommended for FOSS Users)
UnifyCloud is packaged for F-Droid with 100% reproducible builds and zero proprietary tracking libraries.
1. Install the [F-Droid Client](https://f-droid.org/) if not already installed.
2. Search for **UnifyCloud** (Package ID: `dev.leonardobani.unifycloud`).
3. Tap **Install** and accept updates automatically through F-Droid.

### Option B: Download Direct APK Releases
If you do not use F-Droid, download pre-compiled APKs directly from the [GitLab Releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases) page.

We provide both architecture-specific APKs (~45 MB) and a universal APK (~95 MB):

| APK File (Latest Permalink / Versioned) | Target Device |
|---|---|
| `unifycloud-android-arm64-v8a.apk` (`unifycloud-<version>-android-arm64-v8a.apk`) | **Recommended.** Modern smartphones & tablets (built within the last 7 years). |
| `unifycloud-android-armeabi-v7a.apk` (`unifycloud-<version>-android-armeabi-v7a.apk`) | Legacy 32-bit Android smartphones. |
| `unifycloud-android-x86_64.apk` (`unifycloud-<version>-android-x86_64.apk`) | Android emulators, ChromeOS Chromebooks, Intel-based tablets. |
| `unifycloud-android-universal.apk` (`unifycloud-<version>-android-universal.apk`) | Universal fat APK containing all architectures combined. |

#### Installing via ADB (Command Line)
```bash
adb install -r unifycloud-android-arm64-v8a.apk
```

#### Installing via File Manager on Device
1. Open the downloaded `.apk` file using your Android File Manager.
2. If prompted, grant permission to *"Install unknown apps"* for your browser or file manager.
3. Tap **Install** and then **Open**.

### ⚠️ Critical Android Permissions & Setup

To ensure uninterrupted cloud synchronization and local file access:

1. **All Files Access (`MANAGE_EXTERNAL_STORAGE`)**:
   - On Android 11 and above, UnifyCloud will prompt you to enable *"Allow access to manage all files"*.
   - This permission is required to allow UnifyCloud to browse local directories (Photos, Documents, Downloads) and execute bidirectional folder synchronization.
2. **Battery Optimization Exemption (Unrestricted Battery)**:
   - By default, Android aggressive battery managers (Doze mode, OEM task killers) will freeze or kill background apps after 1–3 minutes when the screen turns off.
   - Go to: **Settings** ➔ **Apps** ➔ **UnifyCloud** ➔ **Battery** ➔ Select **Unrestricted** (or "Don't Optimize").
   - This ensures background uploads, downloads, and scheduled sync rules finish without interruption.
3. **Notification Permission**:
   - Required on Android 13+ to display the ongoing Foreground Service notification indicating active transfer speeds (`MB/s`) and percentage.

---

## 2. 🐧 Linux Desktop

UnifyCloud supports all major Linux distributions (Fedora, Ubuntu, Debian, Arch Linux, openSUSE, Pop!_OS, Bazzite, SteamOS).

### Option A: Flatpak (Recommended)
Flatpak provides a sandboxed, dependency-free container that works across every Linux distribution.

#### Installing a Downloaded `.flatpak` Bundle (Website / GitLab Releases):
1. Ensure `flatpak` is installed on your system ([Flatpak Quick Setup](https://flatpak.org/setup/)).
2. Enable the Flathub remote (required once so Flatpak can automatically fetch the `org.freedesktop.Platform//26.08` runtime):
   ```bash
   flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
   ```
3. Download `unifycloud-x86_64.flatpak` from the UnifyCloud website or [GitLab Releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases), then double-click it in **GNOME Software** / **KDE Discover** or install it from the terminal:
   ```bash
   flatpak install --user unifycloud-x86_64.flatpak
   ```
   *(If you already installed an earlier `.flatpak` bundle and want to reinstall or upgrade from a newer file, pass `--reinstall`: `flatpak install --user --reinstall unifycloud-x86_64.flatpak`.)*

#### Installing from Flathub (Once Published):
```bash
flatpak install flathub dev.leonardobani.unifycloud
```

#### Running & Uninstalling the Flatpak Application:
UnifyCloud will appear in your desktop application launcher (GNOME Dash, KDE Kickoff, etc.). You can also run or uninstall it via terminal:
```bash
# Run UnifyCloud:
flatpak run dev.leonardobani.unifycloud

# Uninstall UnifyCloud:
flatpak uninstall dev.leonardobani.unifycloud
```

#### Flatpak Security & Sandbox Permissions:
The Flatpak manifests (`packaging/flatpak/dev.leonardobani.unifycloud.yml` and the offline Flathub build in `packaging/flatpak/flathub/`) include configured sandbox permissions:
- `--share=network`: Connects to cloud provider APIs.
- `--share=ipc`, `--socket=wayland`, `--socket=fallback-x11`, and `--device=dri`: Native graphics and GPU acceleration on both Wayland and X11 display servers.
- `--socket=pulseaudio`: Audio output for the built-in **Video QuickPeek** player.
- `--filesystem=home` and `--filesystem=/run/media`: Grants access to your home directory and removable media for browsing and folder sync.
- `--talk-name=org.freedesktop.secrets`: Connects to your system Keyring (GNOME Keyring / KWallet) to store OAuth tokens securely.
- `--talk-name=org.freedesktop.Notifications`, `--talk-name=org.kde.StatusNotifierWatcher`, and `--own-name=org.kde.StatusNotifierItem-2-1/2`: Desktop notifications and System Tray (SNI) integration (alongside automatic XDG `FileChooser`, `OpenURI`, and `Background` portals for Flatpak autostart).

---

### Option B: Standalone Release Bundle (Native Binary)

If you prefer running UnifyCloud natively without Flatpak:

1. Download the `unifycloud-linux-x64.tar.gz` archive from [GitLab Releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases).
2. Extract the archive:
   ```bash
   tar -xzf unifycloud-linux-x64.tar.gz
   cd unifycloud-linux-x64/
   ```
3. Ensure runtime dependencies are installed:
   - **Debian / Ubuntu / Linux Mint**:
     ```bash
     sudo apt update && sudo apt install -y libgtk-3-0 libsecret-1-0 libjson-glib-1.0-0
     ```
   - **Fedora / RHEL / CentOS**:
     ```bash
     sudo dnf install -y gtk3 libsecret json-glib
     ```
   - **Arch Linux / Manjaro**:
     ```bash
     sudo pacman -S gtk3 libsecret json-glib
     ```
4. Run the executable:
   ```bash
   ./unifycloud
   ```

---

## 3. 🪟 Windows Desktop

### Option A: Windows Installer (`.exe`, Recommended)
1. Download the latest installer directly from [GitLab Releases (`UnifyCloud-Setup-x64.exe`)](https://gitlab.com/unifycloud-app/unifycloud/-/releases/permalink/latest/downloads/UnifyCloud-Setup-x64.exe) (or browse [all releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases)).
2. Run the downloaded `UnifyCloud-Setup-<version>-x64.exe` wizard:
   - Installs **per-user** by default (`%LOCALAPPDATA%\Programs\UnifyCloud`) with **no Administrator UAC prompt required** (you can optionally choose an all-users install).
   - Creates a Start Menu shortcut (with Windows toast notification `AppUserModelID` integration) and offers optional **Desktop shortcut** and **Launch in background on Windows startup** checkboxes.
   - Cleanly uninstallable anytime from **Settings ➔ Apps ➔ Installed apps**.

### Option B: Portable Archive (`.zip`)
1. Download the latest portable archive from [GitLab Releases (`unifycloud-windows-x64.zip`)](https://gitlab.com/unifycloud-app/unifycloud/-/releases/permalink/latest/downloads/unifycloud-windows-x64.zip).
2. Right-click the `.zip` file and select **Extract All...** to a permanent location (e.g., `C:\Users\<YourUser>\AppData\Local\Programs\UnifyCloud`).
3. Double-click `unifycloud.exe` to launch the application.
4. *(Optional)* Right-click `unifycloud.exe` ➔ **Pin to Start** or **Pin to taskbar**.

### Verify Download Integrity (SHA-256)
Compare your downloaded file's hash against [`SHA256SUMS.txt`](https://gitlab.com/unifycloud-app/unifycloud/-/releases/permalink/latest/downloads/SHA256SUMS.txt) in PowerShell:
```powershell
Get-FileHash .\UnifyCloud-Setup-*.exe -Algorithm SHA256
```

### Runtime Prerequisites
- Official Windows release packages bundle the required **Microsoft Visual C++ Runtime DLLs** (`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`). If you ever encounter a missing runtime error on a stripped Windows image, install the [Microsoft Visual C++ 2015–2022 Redistributable (x64)](https://aka.ms/vs/17/release/vc_redist.x64.exe).

### Windows Defender SmartScreen Note
If Windows SmartScreen displays *"Windows protected your PC"* on the first run (because the free open-source binary is distributed without a paid code-signing certificate):
1. Click **More info**.
2. *(Optional)* Verify the SHA-256 hash against `SHA256SUMS.txt`.
3. Click **Run anyway**.

---

## 4. 🍎 macOS & iOS

### macOS Desktop:
1. Download `UnifyCloud-macOS.dmg` from [GitLab Releases](https://gitlab.com/unifycloud-app/unifycloud/-/releases).
2. Open the `.dmg` file and drag **UnifyCloud.app** into your **Applications** folder.
3. Launch UnifyCloud from Launchpad or Spotlight.

> [!NOTE]
> If macOS Gatekeeper displays *"UnifyCloud cannot be opened because developer cannot be verified"*:
> 1. Open **System Settings** ➔ **Privacy & Security**.
> 2. Scroll down to the **Security** section.
> 3. Click **Open Anyway** next to UnifyCloud.

---

### iOS (iPhone & iPad):
Due to Apple App Store restrictions on third-party cloud engines and compilation models, iOS binaries can be installed via:
1. **Apple TestFlight**: Join our public testing channel via GitLab Releases.
2. **Sideloading (AltStore / Sideloadly / TrollStore)**:
   - Download the `.ipa` file from GitLab Releases.
   - Sideload using your personal Apple ID.

---

## 5. 🖥️ Desktop System Integration (Tray & Autostart)

On **Linux**, **Windows**, and **macOS**, UnifyCloud integrates with your desktop environment:

- **System Tray & Minimize to Tray**:
  - When **Minimize to System Tray** is enabled in **Settings ➔ Desktop & System** (enabled by default), closing the window hides UnifyCloud to the system tray instead of exiting, allowing active transfers and scheduled sync rules to continue running.
  - Uses a clean monochrome tray icon with OS template tinting (matching light/dark system panels automatically), and displays **live transfer counts & speeds AND live sync progress** (active rule name, percentage, and speed), with quick actions to **Show Window**, **Hide Window**, or **Quit** (which cleanly stops media streams and wipes any ephemeral Crypt vault previews before exit).
- **Autostart on Boot (Linux, Windows & macOS)**:
  - Enable **Autostart on Boot** in **Settings ➔ Desktop & System** to launch UnifyCloud automatically with `--background` at login across all desktop platforms:
    - **Linux (Flatpak)**: Uses the native **XDG Desktop Background Portal** (`org.freedesktop.portal.Background`) over GDBus.
    - **Linux (Native / AppImage)**: Creates `~/.config/autostart/dev.leonardobani.unifycloud.desktop` (or `$XDG_CONFIG_HOME/autostart/...`), automatically resolving `$APPIMAGE` when running an AppImage.
    - **Windows**: Registers a per-user startup entry in `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
    - **macOS**: Creates a per-user LaunchAgent plist at `~/Library/LaunchAgents/dev.leonardobani.unifycloud.plist` (`RunAtLoad`).
- **Hidden Startup Flags & Deep-Link Arguments**:
  - Launch UnifyCloud minimized to the tray using `--background` or `--minimized`.
  - Pass a supported cloud URL (Google Drive, OneDrive/SharePoint, Dropbox, or Nextcloud) as a CLI argument—or open it via Linux `GApplication::open`—to resolve and open it directly inside UnifyCloud.

---

## 6. 🛠️ Building from Source (Developer Guide)

If you want to contribute, modify code, or compile UnifyCloud from scratch, follow these instructions.

### Prerequisites

| Tool | Minimum Version | Notes |
|---|---|---|
| **Flutter SDK** | `3.50.1+` (Dart `3.14.0+`) | Run `flutter doctor` to verify setup |
| **Go Compiler** | `1.26+` | Required to compile the CGO Rclone core (`v1.75.1`) |
| **C/C++ Compiler** | GCC 11+ or Clang 14+ | Host CGO toolchain |
| **CMake & Ninja** | Latest | Required for Linux/Windows native desktop embedding |
| **Android NDK & JDK** | NDK `r28` (`28.2.13676358`), JDK `17` | Required for cross-compiling Go backend for Android ABIs |
| **Xcode** | `15+` | Required for macOS and iOS compilation |

---

### Step 1: Clone the Repository
```bash
git clone https://gitlab.com/unifycloud-app/unifycloud.git
cd unifycloud
```

---

### Step 2: Cross-Compile the Native Go Backend (`librclone_wrapper`)

The embedded Go backend must be compiled into native dynamic libraries (`.so`, `.dll`, `.dylib`) or static archives before launching Flutter.

#### A. For Linux Desktop:
```bash
cd go_backend
go build -ldflags="-s -w" -buildmode=c-shared -o librclone_wrapper.so main.go
cd ..
```

#### B. For Android (All ABIs: `arm64-v8a`, `armeabi-v7a`, `x86_64`):
Ensure Android NDK is installed and run the automated compilation script:
```bash
# On Linux / macOS:
bash scripts/build_go_android.sh

# On Windows:
scripts\build_go_android.bat
```
This automatically compiles `librclone_wrapper.so` for each ABI and outputs them to `android/app/src/main/jniLibs/<abi>/`. You can also pass `--abi <abi>` to build a single ABI or `--check-env` to verify your NDK toolchain. During `flutter build apk`, Gradle's `buildGoAndroid` task also invokes this script automatically (and falls back to debug signing when `android/key.properties` is absent so local release builds work out of the box).

#### C. For Windows Desktop (Installer & Portable Release):
Building on Windows requires **Visual Studio 2022** (*Desktop development with C++* workload **plus the C++ ATL component** `atlstr.h` required by `flutter_secure_storage_windows`), **Go 1.26+**, **MinGW-w64 GCC** (for CGO), and **Inno Setup 6** (for the `.exe` installer).

You can run the automated build and packaging script directly from PowerShell (see [`packaging/windows/README.md`](../../packaging/windows/README.md) for full Windows VM setup steps):
```powershell
# Verify all Windows build prerequisites
.\packaging\windows\build_windows_release.ps1 -CheckEnv

# Build librclone_wrapper.dll, Flutter Windows release, .exe installer, .zip portable, and SHA256SUMS.txt
.\packaging\windows\build_windows_release.ps1
```

Or compile just the Go DLL manually with MinGW-w64 GCC:
```cmd
cd go_backend
set CGO_ENABLED=1
set CC=gcc
go build -ldflags="-s -w" -buildmode=c-shared -o librclone_wrapper.dll main.go
cd ..
```

#### D. For macOS Desktop:
```bash
cd go_backend
go build -ldflags="-s -w" -buildmode=c-shared -o librclone_wrapper.dylib main.go
cd ..
```

#### E. For iOS (Device & Simulator):
```bash
bash scripts/build_go_ios.sh
```

---

### Step 3: Fetch Flutter Dependencies & Verify
```bash
flutter pub get
dart analyze
flutter test
```

---

### Step 4: Run or Build Release

#### Run in Debug Mode:
```bash
# Linux:
flutter run -d linux

# Android:
flutter run -d android

# Windows:
flutter run -d windows

# macOS:
flutter run -d macos
```

#### Build Production Releases:
```bash
# Android Release APK (split per ABI for smaller size):
flutter build apk --release --split-per-abi

# Linux Release Bundle:
flutter build linux --release

# Linux Standalone Flatpak Bundle (offline source build via org.flatpak.Builder):
cd packaging/flatpak/flathub
flatpak run org.flatpak.Builder --disable-rofiles-fuse --default-branch=stable --repo=repo --force-clean --sandbox build-dir dev.leonardobani.unifycloud.yml
flatpak build-bundle --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo repo ../unifycloud-x86_64.flatpak dev.leonardobani.unifycloud stable

# Windows Release Bundle:
flutter build windows --release

# macOS Release App:
flutter build macos --release
```

#### Automated Multi-Target Release Script (Android + Linux + Flatpak):
For maintainers cutting official GitLab releases with SHA-256 checksums:
```bash
# Build Android universal & split-per-ABI APKs, Linux x64 .tar.gz, and Flatpak .flatpak locally:
./scripts/release.sh --build-only

# Bump version, tag, build, and publish to GitLab Releases:
export GITLAB_TOKEN="glpat-..."
./scripts/release.sh --bump patch
```

The resulting executables and packages will be located under `build/` (and `dist/` when using `scripts/release.sh` or `build_windows_release.ps1`).
