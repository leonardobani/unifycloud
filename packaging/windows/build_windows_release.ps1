<#
.SYNOPSIS
    Builds and packages UnifyCloud for Windows (x64):
      - Go CGO shared library (librclone_wrapper.dll)
      - Flutter Windows release bundle (with bundled VC++ Runtime DLLs)
      - Inno Setup installer (dist\UnifyCloud-Setup-<version>-x64.exe)
      - Portable ZIP archive (dist\unifycloud-<version>-windows-x64.zip)
      - SHA-256 checksums (dist\SHA256SUMS.txt)

.PARAMETER CheckEnv
    Verifies all required Windows build tools (Visual Studio + C++ ATL, Go, MinGW-w64 GCC,
    Flutter, Inno Setup) and exits without building.

.PARAMETER Version
    Override release version (e.g. "2.1.1"). Defaults to the version in pubspec.yaml.

.PARAMETER BuildNumber
    Override build number (e.g. "5"). Defaults to the +build suffix in pubspec.yaml (or "1").

.PARAMETER RunGoTests
    Run `go test ./...` inside go_backend before building librclone_wrapper.dll.

.PARAMETER SkipInstaller
    Build the Flutter release and portable ZIP only, skipping Inno Setup compilation.

.PARAMETER SkipGoBuild
    Skip compiling Go CGO backend and reuse an existing prebuilt go_backend\librclone_wrapper.dll.

.PARAMETER DartDefines
    Optional extra --dart-define arguments (e.g. @("UC_DRIVE_CLIENT_ID=...")).

.EXAMPLE
    .\packaging\windows\build_windows_release.ps1 -CheckEnv
    .\packaging\windows\build_windows_release.ps1
    .\packaging\windows\build_windows_release.ps1 -Version 2.1.1 -BuildNumber 6 -RunGoTests
#>
[CmdletBinding()]
param(
    [switch]$CheckEnv,
    [string]$Version,
    [string]$BuildNumber,
    [switch]$RunGoTests,
    [switch]$SkipInstaller,
    [switch]$SkipGoBuild,
    [string[]]$DartDefines = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$GoBackendDir = Join-Path $ProjectRoot "go_backend"
$GoDllPath = Join-Path $GoBackendDir "librclone_wrapper.dll"
$ReleaseDir = Join-Path $ProjectRoot "build\windows\x64\runner\Release"
$DistDir = Join-Path $ProjectRoot "dist"
$IssScript = Join-Path $PSScriptRoot "unifycloud.iss"

function Write-Step([string]$Message) {
    Write-Host ""
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Ok([string]$Message) {
    Write-Host "  [OK]   $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "  [WARN] $Message" -ForegroundColor Yellow
}

function Write-Fail([string]$Message) {
    Write-Host "  [FAIL] $Message" -ForegroundColor Red
}

function Get-PubspecVersion {
    $pubspec = Join-Path $ProjectRoot "pubspec.yaml"
    $line = Get-Content $pubspec | Where-Object { $_ -match '^\s*version:\s*([^\s+#]+)' } | Select-Object -First 1
    if (-not $line) {
        throw "Could not parse version from $pubspec"
    }
    return $Matches[1].Trim()
}

function Get-PubspecBuildNumber {
    $pubspec = Join-Path $ProjectRoot "pubspec.yaml"
    $line = Get-Content $pubspec | Where-Object { $_ -match '^\s*version:\s*([^\s#]+)' } | Select-Object -First 1
    if ($line -and $Matches[1] -match '\+(.+)$') {
        return $Matches[1].Trim()
    }
    return "1"
}

function Get-ExpectedFlutterVersion {
    $verFile = Join-Path $ProjectRoot ".flutter-version"
    if (Test-Path $verFile) {
        return (Get-Content $verFile -Raw).Trim()
    }
    return $null
}

function Find-VsInstallPath {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) {
        return $null
    }
    $path = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    if ($path -and (Test-Path $path)) {
        return $path.Trim()
    }
    return $null
}

function Test-VsAtlInstalled([string]$VsPath) {
    if (-not $VsPath) { return $false }
    $atlHeader = Get-ChildItem -Path (Join-Path $VsPath "VC\Tools\MSVC") -Filter "atlstr.h" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    return ($null -ne $atlHeader)
}

function Find-IsccPath {
    $cmd = Get-Command "ISCC.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = @(
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
        "C:\ProgramData\chocolatey\bin\ISCC.exe"
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path $candidate)) {
            return $candidate
        }
    }
    return $null
}

function Find-VcRedistCrtDir([string]$VsPath) {
    if ($VsPath) {
        $redistRoot = Join-Path $VsPath "VC\Redist\MSVC"
        if (Test-Path $redistRoot) {
            $crtDirs = Get-ChildItem -Path $redistRoot -Directory -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending |
                ForEach-Object {
                    Get-ChildItem -Path (Join-Path $_.FullName "x64") -Directory -Filter "Microsoft.VC*.CRT" -ErrorAction SilentlyContinue
                }
            $selected = $crtDirs | Select-Object -First 1
            if ($selected) {
                return $selected.FullName
            }
        }
    }

    # Fallback for headless CI runners where VC++ CRT Redistributable DLLs are installed in System32
    $sys32 = Join-Path $env:SystemRoot "System32"
    if ($sys32 -and
        (Test-Path (Join-Path $sys32 "msvcp140.dll")) -and
        (Test-Path (Join-Path $sys32 "vcruntime140.dll")) -and
        (Test-Path (Join-Path $sys32 "vcruntime140_1.dll"))) {
        return $sys32
    }
    return $null
}

function Invoke-EnvironmentCheck {
    Write-Step "Checking Windows build environment"
    $allOk = $true

    # 1. Flutter
    $flutterCmd = Get-Command "flutter" -ErrorAction SilentlyContinue
    if ($flutterCmd) {
        $flutterVerOut = (& flutter --version 2>&1 | Select-Object -First 1)
        $expected = Get-ExpectedFlutterVersion
        Write-Ok "Flutter found: $flutterVerOut"
        if ($expected -and ($flutterVerOut -notmatch [regex]::Escape($expected))) {
            Write-Warn "Repo .flutter-version expects Flutter $expected (consider aligning versions)."
        }
    } else {
        Write-Fail "Flutter not found on PATH. Install Flutter SDK and add flutter\bin to PATH."
        $allOk = $false
    }

    # 2. Go & 3. MinGW-w64 GCC (skipped when reusing a prebuilt librclone_wrapper.dll)
    if ($SkipGoBuild) {
        if (Test-Path $GoDllPath) {
            $dllSizeMb = [math]::Round((Get-Item $GoDllPath).Length / 1MB, 2)
            Write-Ok "Using prebuilt librclone_wrapper.dll ($dllSizeMb MB) (-SkipGoBuild)"
        } else {
            Write-Fail "Prebuilt librclone_wrapper.dll not found at $GoDllPath (required with -SkipGoBuild)."
            $allOk = $false
        }
    } else {
        $goCmd = Get-Command "go" -ErrorAction SilentlyContinue
        if ($goCmd) {
            $goVer = (& go version 2>&1)
            Write-Ok "Go found: $goVer"
        } else {
            Write-Fail "Go not found on PATH. Install Go 1.26+ (winget install GoLang.Go)."
            $allOk = $false
        }

        $gccCmd = Get-Command "gcc" -ErrorAction SilentlyContinue
        if ($gccCmd) {
            $gccVer = (& gcc --version 2>&1 | Select-Object -First 1)
            Write-Ok "MinGW-w64 GCC found: $gccVer ($($gccCmd.Source))"
        } else {
            Write-Fail "MinGW-w64 gcc not found on PATH (required for CGO librclone_wrapper.dll). Install via: winget install BrechtSanders.WinLibs.POSIX.UCRT"
            $allOk = $false
        }
    }

    # 4. Visual Studio C++ Build Tools + ATL
    $vsPath = Find-VsInstallPath
    if ($vsPath) {
        Write-Ok "Visual Studio C++ tools found: $vsPath"
        if (Test-VsAtlInstalled $vsPath) {
            Write-Ok "Visual Studio C++ ATL (atlstr.h) is installed (required by flutter_secure_storage_windows)"
        } else {
            Write-Fail "Visual Studio C++ ATL (atlstr.h) is MISSING! Open Visual Studio Installer -> Modify -> Individual components -> check 'C++ ATL for latest v143 build tools (x86 & x64)'."
            $allOk = $false
        }
    } else {
        Write-Fail "Visual Studio 2022 (Desktop development with C++ workload) not found."
        $allOk = $false
    }

    # 5. Inno Setup 6
    $iscc = Find-IsccPath
    if ($iscc) {
        Write-Ok "Inno Setup found: $iscc"
    } elseif ($SkipInstaller) {
        Write-Warn "Inno Setup not found (OK because -SkipInstaller was specified)."
    } else {
        Write-Fail "Inno Setup 6 (ISCC.exe) not found. Install via: winget install JRSoftware.InnoSetup"
        $allOk = $false
    }

    # 6. NuGet (optional check - local_auth_windows auto-downloads if absent)
    $nugetCmd = Get-Command "nuget" -ErrorAction SilentlyContinue
    if ($nugetCmd) {
        Write-Ok "NuGet CLI found: $($nugetCmd.Source)"
    } else {
        Write-Warn "NuGet CLI not on PATH (local_auth_windows CMake will auto-download nuget.exe if internet is available)."
    }

    if (-not $allOk) {
        throw "One or more required Windows build prerequisites are missing. See errors above."
    }
    Write-Ok "All required prerequisites are present!"
}

# --- Main ---

if ($CheckEnv) {
    Invoke-EnvironmentCheck
    exit 0
}

Invoke-EnvironmentCheck

if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = Get-PubspecVersion
} else {
    $Version = $Version.TrimStart("v")
}

if ([string]::IsNullOrWhiteSpace($BuildNumber)) {
    $BuildNumber = Get-PubspecBuildNumber
}

Write-Step "Building UnifyCloud v$Version+$BuildNumber for Windows (x64)"

# 1. Build Go CGO shared library (librclone_wrapper.dll)
if ($SkipGoBuild) {
    Write-Step "Step 1/5: Verifying prebuilt Go Rclone backend (librclone_wrapper.dll)"
    if (-not (Test-Path $GoDllPath)) {
        throw "Prebuilt DLL not found at $GoDllPath (required with -SkipGoBuild)."
    }
    $dllSizeMb = [math]::Round((Get-Item $GoDllPath).Length / 1MB, 2)
    Write-Ok "Using prebuilt librclone_wrapper.dll ($dllSizeMb MB)"
} else {
    Write-Step "Step 1/5: Compiling Go Rclone backend (librclone_wrapper.dll)"
    Push-Location $GoBackendDir
    try {
        $env:CGO_ENABLED = "1"
        $env:GOOS = "windows"
        $env:GOARCH = "amd64"
        $env:CC = "gcc"

        if ($RunGoTests) {
            Write-Step "Running Go backend unit tests on Windows"
            & go test ./...
            if ($LASTEXITCODE -ne 0) {
                throw "Go backend tests failed with exit code $LASTEXITCODE"
            }
            Write-Ok "Go backend tests passed"
        }

        if (Test-Path $GoDllPath) {
            Remove-Item $GoDllPath -Force
        }

        & go build "-ldflags=-s -w" -buildmode=c-shared -o $GoDllPath .
        if ($LASTEXITCODE -ne 0) {
            throw "Go CGO build failed with exit code $LASTEXITCODE"
        }
        if (-not (Test-Path $GoDllPath)) {
            throw "Expected DLL not found at $GoDllPath"
        }

        $dllSizeMb = [math]::Round((Get-Item $GoDllPath).Length / 1MB, 2)
        Write-Ok "Built librclone_wrapper.dll ($dllSizeMb MB)"
    } finally {
        Pop-Location
    }
}

# 2. Build Flutter Windows release bundle
Write-Step "Step 2/5: Building Flutter Windows release bundle"
Push-Location $ProjectRoot
try {
    # Tell windows/CMakeLists.txt to install the freshly compiled librclone_wrapper.dll
    # without re-invoking go build under MSVC's environment.
    $env:SKIP_GO_BACKEND_BUILD = "1"

    & flutter pub get
    if ($LASTEXITCODE -ne 0) {
        throw "flutter pub get failed with exit code $LASTEXITCODE"
    }

    $flutterArgs = @(
        "build", "windows", "--release",
        "--build-name=$Version",
        "--build-number=$BuildNumber"
    )
    foreach ($def in $DartDefines) {
        if (-not [string]::IsNullOrWhiteSpace($def)) {
            $flutterArgs += "--dart-define=$def"
        }
    }

    # Forward optional OAuth CI/env overrides if explicitly set in environment
    foreach ($envKey in @(
        "UC_DRIVE_CLIENT_ID",
        "UC_DRIVE_CLIENT_SECRET",
        "UC_DROPBOX_CLIENT_ID",
        "UC_DROPBOX_CLIENT_SECRET",
        "UC_ONEDRIVE_CLIENT_ID",
        "UC_ONEDRIVE_CLIENT_SECRET"
    )) {
        $val = [Environment]::GetEnvironmentVariable($envKey)
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            $flutterArgs += "--dart-define=$envKey=$val"
        }
    }

    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build windows --release failed with exit code $LASTEXITCODE"
    }
} finally {
    Remove-Item Env:SKIP_GO_BACKEND_BUILD -ErrorAction SilentlyContinue
    Pop-Location
}

# Verify critical bundle outputs
foreach ($requiredFile in @("unifycloud.exe", "unifycloud-ui.exe", "librclone_wrapper.dll", "flutter_windows.dll")) {
    $fullPath = Join-Path $ReleaseDir $requiredFile
    if (-not (Test-Path $fullPath)) {
        throw "Release bundle is missing required file: $fullPath"
    }
}
Write-Ok "Flutter Windows release bundle verified at $ReleaseDir"

# 3. Bundle Visual C++ Runtime DLLs & check MinGW DLL dependencies
Write-Step "Step 3/5: Bundling Visual C++ Runtime DLLs and inspecting native imports"
$vsPath = Find-VsInstallPath
$crtDir = Find-VcRedistCrtDir $vsPath
if ($crtDir) {
    $vcDlls = @("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll")
    foreach ($dll in $vcDlls) {
        $src = Join-Path $crtDir $dll
        if (Test-Path $src) {
            Copy-Item -Path $src -Destination (Join-Path $ReleaseDir $dll) -Force
            Write-Ok "Bundled VC++ runtime: $dll"
        } else {
            Write-Warn "VC++ runtime DLL not found in ${crtDir}: $dll"
        }
    }
} else {
    Write-Warn "Could not locate Visual Studio VC++ CRT Redist folder. End users will need VC++ 2015-2022 Redistributable installed."
}

# Check if librclone_wrapper.dll dynamically links any MinGW runtime DLLs and bundle them if needed
$objdump = Get-Command "objdump" -ErrorAction SilentlyContinue
$gccCmd = Get-Command "gcc" -ErrorAction SilentlyContinue
if ($objdump -and $gccCmd) {
    $imports = & objdump -p (Join-Path $ReleaseDir "librclone_wrapper.dll") 2>$null |
        Select-String "DLL Name:" |
        ForEach-Object { ($_ -split "DLL Name:")[1].Trim() }
    $gccDir = Split-Path $gccCmd.Source -Parent
    foreach ($imp in $imports) {
        if ($imp -match '^(libgcc|libwinpthread|libstdc\+\+)') {
            $mingwDll = Join-Path $gccDir $imp
            if (Test-Path $mingwDll) {
                Copy-Item -Path $mingwDll -Destination (Join-Path $ReleaseDir $imp) -Force
                Write-Ok "Bundled required MinGW runtime DLL: $imp"
            } else {
                Write-Warn "librclone_wrapper.dll imports $imp but it was not found in $gccDir"
            }
        }
    }
}

# 4. Create Portable ZIP and Inno Setup Installer
Write-Step "Step 4/5: Packaging Portable ZIP and Inno Setup Installer"
if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Path $DistDir | Out-Null
}

$artifacts = @()

# 4a. Portable ZIP
$zipName = "unifycloud-$Version-windows-x64.zip"
$zipPath = Join-Path $DistDir $zipName
if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}

$stagingRoot = Join-Path $env:TEMP ("unifycloud-stage-" + [guid]::NewGuid().ToString("N"))
$stagingFolder = Join-Path $stagingRoot "unifycloud-windows-x64"
try {
    New-Item -ItemType Directory -Path $stagingFolder -Force | Out-Null
    Copy-Item -Path (Join-Path $ReleaseDir "*") -Destination $stagingFolder -Recurse -Force
    Copy-Item -Path (Join-Path $ProjectRoot "LICENSE") -Destination (Join-Path $stagingFolder "LICENSE.txt") -Force
    Compress-Archive -Path $stagingFolder -DestinationPath $zipPath -CompressionLevel Optimal
    $zipSizeMb = [math]::Round((Get-Item $zipPath).Length / 1MB, 2)
    Write-Ok "Created portable ZIP: $zipPath ($zipSizeMb MB)"
    $artifacts += $zipPath
} finally {
    if (Test-Path $stagingRoot) {
        Remove-Item $stagingRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 4b. Inno Setup Installer (.exe)
if (-not $SkipInstaller) {
    $iscc = Find-IsccPath
    $exeName = "UnifyCloud-Setup-$Version-x64.exe"
    $exePath = Join-Path $DistDir $exeName
    if (Test-Path $exePath) {
        Remove-Item $exePath -Force
    }

    & $iscc `
        "/DMyAppVersion=$Version" `
        "/DSourceDir=$ReleaseDir" `
        "/DOutputDir=$DistDir" `
        $IssScript

    if ($LASTEXITCODE -ne 0) {
        throw "Inno Setup compilation failed with exit code $LASTEXITCODE"
    }
    if (-not (Test-Path $exePath)) {
        throw "Expected installer not found at $exePath"
    }

    $exeSizeMb = [math]::Round((Get-Item $exePath).Length / 1MB, 2)
    Write-Ok "Created Windows Installer: $exePath ($exeSizeMb MB)"
    $artifacts = @($exePath) + $artifacts
}

# 5. Generate SHA256SUMS.txt
Write-Step "Step 5/5: Generating SHA256SUMS.txt"
$checksumLines = @()
foreach ($file in $artifacts) {
    $hash = (Get-FileHash -Path $file -Algorithm SHA256).Hash.ToLowerInvariant()
    $name = Split-Path $file -Leaf
    $checksumLines += "$hash  $name"
}
$checksumPath = Join-Path $DistDir "SHA256SUMS.txt"
[System.IO.File]::WriteAllLines($checksumPath, $checksumLines, (New-Object System.Text.UTF8Encoding($false)))
Write-Ok "Wrote checksums to $checksumPath"

Write-Host ""
Write-Host "Build complete! Output files in ${DistDir}:" -ForegroundColor Green
foreach ($line in $checksumLines) {
    Write-Host "  $line"
}
Write-Host ""
Write-Host "Next step: test the installer & zip in your VM, then publish to GitLab Releases:" -ForegroundColor Cyan
Write-Host "  `$env:GITLAB_TOKEN = '<your-gitlab-pat-with-api-scope>'" -ForegroundColor White
Write-Host "  .\packaging\windows\publish_gitlab_release.ps1 -Tag v$Version" -ForegroundColor White
