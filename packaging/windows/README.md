# Building & Publishing UnifyCloud for Windows (VM Guide)

This folder contains the Inno Setup installer script and PowerShell build/publish automation for creating official **Windows x64** releases of UnifyCloud from a Windows 10/11 PC or virtual machine.

> **Automated CI Releases:** Pushing a version tag (`v*`, e.g. `v2.1.1`) now automatically triggers the `build_windows_release` job on GitLab's Windows SaaS runner in `.gitlab-ci.yml` and attaches the Windows installer, portable ZIP, and `SHA256SUMS.txt` to the GitLab Release. This manual VM guide remains supported as a fallback and for local Windows testing.

## 1. One-Time Windows VM Setup

Inside a fresh **Windows 10/11 (64-bit)** VM, install the required toolchain:

1. **Git**:
   ```powershell
   winget install Git.Git
   ```
2. **Visual Studio 2022 Community (or Build Tools)** — required for Flutter Windows desktop compilation:
   - Install the **Desktop development with C++** workload.
   - Under **Individual components**, also check **C++ ATL for latest v143 build tools (x86 & x64)** (required by `flutter_secure_storage_windows` for `<atlstr.h>`).
3. **Go 1.26+** (required for `go_backend/librclone_wrapper.dll`):
   ```powershell
   winget install GoLang.Go
   ```
4. **MinGW-w64 GCC** (Go CGO on Windows requires GCC, not MSVC):
   ```powershell
   winget install BrechtSanders.WinLibs.POSIX.UCRT
   ```
5. **Inno Setup 6** (creates the `.exe` installer):
   ```powershell
   winget install JRSoftware.InnoSetup
   ```
6. **Flutter SDK** (match the version in `.flutter-version`, e.g. `3.50.4`):
   ```powershell
   git clone --depth 1 --branch 3.50.4 https://github.com/flutter/flutter.git C:\flutter
   ```
   Add `C:\flutter\bin` to your Windows User `PATH`, then open a new PowerShell window and run:
   ```powershell
   flutter config --enable-windows-desktop
   ```

## 2. Verify Your VM Environment

Clone the repository and run the prerequisite checker:

```powershell
git clone https://gitlab.com/unifycloud-app/unifycloud.git
cd unifycloud
.\packaging\windows\build_windows_release.ps1 -CheckEnv
```

*(If PowerShell blocks local scripts, run once for the current session: `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`.)*

## 3. Build the Windows Installer & Portable ZIP

```powershell
.\packaging\windows\build_windows_release.ps1
```

This script automatically:
1. Compiles `go_backend\librclone_wrapper.dll` with CGO + stripped symbols (`-ldflags="-s -w"`).
2. Runs `flutter pub get` and `flutter build windows --release`.
3. Bundles Microsoft VC++ Runtime DLLs (`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`) so the app runs out of the box on clean Windows installations.
4. Packages:
   - `dist\UnifyCloud-Setup-<version>-x64.exe` (Inno Setup installer, per-user by default without Admin UAC)
   - `dist\unifycloud-<version>-windows-x64.zip` (portable zero-install archive)
   - `dist\SHA256SUMS.txt` (SHA-256 checksums)

Test both the installer and the portable ZIP inside your VM before publishing.

## 4. Publish to GitLab Releases (Updates Website Downloads Automatically)

1. Push your version tag to GitLab (e.g. `git tag v2.1.1 && git push origin v2.1.1`).
2. Create a GitLab Personal Access Token with the `api` scope (or reuse an existing release token) and run:
   ```powershell
   $env:GITLAB_TOKEN = "<your-gitlab-personal-access-token>"
   .\packaging\windows\publish_gitlab_release.ps1 -Tag v2.1.1
   ```

The script uploads all three files to your **GitLab Generic Package Registry** and attaches fixed direct-download permalinks (`/UnifyCloud-Setup-x64.exe`, `/unifycloud-windows-x64.zip`, `/SHA256SUMS.txt`) to the GitLab Release. The **Download for Windows** buttons on [unifycloud.leonardobani.dev](https://unifycloud.leonardobani.dev/) automatically resolve to the latest release with no website edits needed.

> **Visibility check:** Make sure your GitLab project is **Public** (or enable *Allow anyone to pull from Package Registry* in Project Settings) so website visitors can download directly without signing in.
