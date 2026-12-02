<#
.SYNOPSIS
    Uploads Windows release artifacts from dist\ to the GitLab Generic Package Registry
    and attaches permanent latest-release download links to a GitLab Release.

.DESCRIPTION
    Creates the GitLab Release for -Tag if it does not already exist (idempotent),
    and registers permanent direct asset paths:
      - /UnifyCloud-Setup-x64.exe
      - /unifycloud-windows-x64.zip
      - /SHA256SUMS.txt

    This powers the automatic "latest" download buttons on https://leonardobani.gitlab.io/unifycloud/.

.PARAMETER Tag
    Git tag for the release (e.g. "v1.0.2"). The tag must already be pushed to GitLab.

.PARAMETER Token
    GitLab Personal Access Token with 'api' scope. Defaults to $env:GITLAB_TOKEN.

.PARAMETER ProjectPath
    GitLab project path. Defaults to "leonardobani/unifycloud".

.PARAMETER GitLabUrl
    GitLab instance base URL. Defaults to "https://gitlab.com".

.EXAMPLE
    $env:GITLAB_TOKEN = "glpat-..."
    .\packaging\windows\publish_gitlab_release.ps1 -Tag v1.0.2
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Tag,

    [string]$Token = $env:GITLAB_TOKEN,
    [string]$ProjectPath = "leonardobani/unifycloud",
    [string]$GitLabUrl = "https://gitlab.com"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Ensure TLS 1.2 on Windows PowerShell 5.1
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if ([string]::IsNullOrWhiteSpace($Token)) {
    throw "GitLab token is required. Set `$env:GITLAB_TOKEN or pass -Token '<pat-with-api-scope>'."
}

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$DistDir = Join-Path $ProjectRoot "dist"
$Version = $Tag.TrimStart("v")

$InstallerFile = Join-Path $DistDir "UnifyCloud-Setup-$Version-x64.exe"
$PortableFile = Join-Path $DistDir "unifycloud-$Version-windows-x64.zip"
$ChecksumFile = Join-Path $DistDir "SHA256SUMS.txt"

foreach ($f in @($InstallerFile, $PortableFile, $ChecksumFile)) {
    if (-not (Test-Path $f)) {
        throw "Required build artifact not found: $f. Run .\packaging\windows\build_windows_release.ps1 -Version $Version first."
    }
}

$EncodedProject = [uri]::EscapeDataString($ProjectPath)
$EncodedTag = [uri]::EscapeDataString($Tag)
$ApiBase = "$($GitLabUrl.TrimEnd('/'))/api/v4/projects/$EncodedProject"
$PackageBase = "$ApiBase/packages/generic/unifycloud/$EncodedTag"
$Headers = @{ "PRIVATE-TOKEN" = $Token }

function Upload-PackageFile([string]$LocalPath) {
    $fileName = Split-Path $LocalPath -Leaf
    $uploadUrl = "$PackageBase/$([uri]::EscapeDataString($fileName))"
    Write-Host "==> Uploading $fileName to GitLab Generic Package Registry..." -ForegroundColor Cyan

    $curlCmd = Get-Command "curl.exe" -ErrorAction SilentlyContinue
    if ($curlCmd) {
        & curl.exe --fail --silent --show-error `
            --header "PRIVATE-TOKEN: $Token" `
            --upload-file $LocalPath `
            $uploadUrl | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "curl upload failed for $fileName (exit code $LASTEXITCODE)"
        }
    } else {
        Invoke-RestMethod -Method Put -Uri $uploadUrl -Headers $Headers -InFile $LocalPath -ContentType "application/octet-stream" | Out-Null
    }
    Write-Host "  [OK] Uploaded $fileName" -ForegroundColor Green
    return $uploadUrl
}

$installerUrl = Upload-PackageFile $InstallerFile
$portableUrl = Upload-PackageFile $PortableFile
$checksumUrl = Upload-PackageFile $ChecksumFile

# Check whether a GitLab Release already exists for this tag
Write-Host "==> Checking GitLab Release for tag $Tag..." -ForegroundColor Cyan
$releaseExists = $false
try {
    Invoke-RestMethod -Method Get -Uri "$ApiBase/releases/$EncodedTag" -Headers $Headers | Out-Null
    $releaseExists = $true
    Write-Host "  [OK] Release $Tag already exists; attaching/updating Windows asset links." -ForegroundColor Green
} catch {
    $releaseExists = $false
}

$assetSpecs = @(
    @{
        name      = "UnifyCloud $Version Windows Installer (x64 .exe)"
        url       = $installerUrl
        filepath  = "/UnifyCloud-Setup-x64.exe"
        link_type = "package"
    },
    @{
        name      = "UnifyCloud $Version Windows Portable (x64 .zip)"
        url       = $portableUrl
        filepath  = "/unifycloud-windows-x64.zip"
        link_type = "package"
    },
    @{
        name      = "Windows SHA-256 Checksums (SHA256SUMS.txt)"
        url       = $checksumUrl
        filepath  = "/SHA256SUMS.txt"
        link_type = "other"
    }
)

if (-not $releaseExists) {
    Write-Host "==> Creating GitLab Release $Tag..." -ForegroundColor Cyan
    $body = @{
        name        = "UnifyCloud $Tag"
        tag_name    = $Tag
        description = "Release $Tag of UnifyCloud, including Windows x64 installer (.exe), portable archive (.zip), and SHA-256 checksums."
        assets      = @{
            links = $assetSpecs
        }
    } | ConvertTo-Json -Depth 6

    Invoke-RestMethod -Method Post -Uri "$ApiBase/releases" -Headers $Headers -ContentType "application/json" -Body $body | Out-Null
    Write-Host "  [OK] Created release $Tag with Windows asset links." -ForegroundColor Green
} else {
    $existingLinks = Invoke-RestMethod -Method Get -Uri "$ApiBase/releases/$EncodedTag/assets/links" -Headers $Headers
    foreach ($spec in $assetSpecs) {
        # Remove any previous link sharing the same direct asset filepath so re-uploads are idempotent
        $dup = $existingLinks | Where-Object { $_.direct_asset_url -like "*$($spec.filepath)" -or $_.name -eq $spec.name }
        foreach ($d in $dup) {
            Invoke-RestMethod -Method Delete -Uri "$ApiBase/releases/$EncodedTag/assets/links/$($d.id)" -Headers $Headers | Out-Null
        }

        $linkBody = $spec | ConvertTo-Json -Depth 4
        Invoke-RestMethod -Method Post -Uri "$ApiBase/releases/$EncodedTag/assets/links" -Headers $Headers -ContentType "application/json" -Body $linkBody | Out-Null
        Write-Host "  [OK] Attached asset link: $($spec.filepath)" -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "Published! Permanent latest-release website links:" -ForegroundColor Green
Write-Host "  Installer: $($GitLabUrl.TrimEnd('/'))/$ProjectPath/-/releases/permalink/latest/downloads/UnifyCloud-Setup-x64.exe"
Write-Host "  Portable:  $($GitLabUrl.TrimEnd('/'))/$ProjectPath/-/releases/permalink/latest/downloads/unifycloud-windows-x64.zip"
Write-Host "  Checksums: $($GitLabUrl.TrimEnd('/'))/$ProjectPath/-/releases/permalink/latest/downloads/SHA256SUMS.txt"
