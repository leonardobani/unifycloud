#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# UnifyCloud Build & GitLab Release Script (Android + Linux + Flatpak)
# ==============================================================================
# Compiles:
#   - Android Universal APK
#   - Android Split-per-ABI APKs (arm64-v8a, armeabi-v7a, x86_64)
#   - Linux x64 Release Archive (.tar.gz)
#   - Flatpak Standalone Bundle (.flatpak)
#   - SHA-256 Checksums (SHA256SUMS-linux-android.txt)
#
# Automatically bumps the patch version (+1 from latest git tag / pubspec.yaml),
# updates pubspec.yaml, creates & pushes the git tag, uploads all artifacts to
# the GitLab Generic Package Registry, and creates/updates the GitLab Release.
#
# Usage:
#   export GITLAB_TOKEN="glpat-..."
#   ./scripts/release.sh
#   ./scripts/release.sh --bump minor
#   ./scripts/release.sh --version 1.2.0
#   ./scripts/release.sh --dry-run
#   ./scripts/release.sh --build-only
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$PROJECT_ROOT/dist"
PUBSPEC="$PROJECT_ROOT/pubspec.yaml"

GITLAB_URL="${GITLAB_URL:-https://gitlab.com}"
GITLAB_PROJECT="${GITLAB_PROJECT:-leonardobani/unifycloud}"
GITLAB_TOKEN="${GITLAB_TOKEN:-}"

BUMP_KIND="patch"
OVERRIDE_VERSION=""
SKIP_GO_ANDROID=false
SKIP_APK=false
SKIP_LINUX=false
SKIP_FLATPAK=false
BUILD_ONLY=false
NO_TAG=false
DRY_RUN=false

usage() {
    cat <<'EOF'
Usage: ./scripts/release.sh [options]

Options:
  --version X.Y.Z       Set explicit release version (default: auto +1 patch)
  --bump patch|minor|major
                        Which semver component to increment (default: patch)
  --token TOKEN         GitLab Personal Access Token with 'api' scope (or $GITLAB_TOKEN)
  --project PATH        GitLab project path (default: leonardobani/unifycloud)
  --gitlab-url URL      GitLab base URL (default: https://gitlab.com)
  --skip-go-android     Skip rebuilding Android Go jniLibs via scripts/build_go_android.sh
  --skip-apk            Skip building Android universal & split-per-ABI APKs
  --skip-linux          Skip building Linux x64 release tar.gz
  --skip-flatpak        Skip building Flatpak bundle
  --no-tag              Do not bump pubspec.yaml, commit, or push a git tag
  --build-only          Build artifacts into dist/ only (no git tag, push, or GitLab upload)
  --dry-run             Print planned version, changelog, builds, and uploads without executing
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --version)
            OVERRIDE_VERSION="${2:-}"
            shift 2
            ;;
        --bump)
            BUMP_KIND="${2:-patch}"
            shift 2
            ;;
        --token)
            GITLAB_TOKEN="${2:-}"
            export GITLAB_TOKEN
            shift 2
            ;;
        --project)
            GITLAB_PROJECT="${2:-}"
            shift 2
            ;;
        --gitlab-url)
            GITLAB_URL="${2:-}"
            shift 2
            ;;
        --skip-go-android)
            SKIP_GO_ANDROID=true
            shift
            ;;
        --skip-apk)
            SKIP_APK=true
            shift
            ;;
        --skip-linux)
            SKIP_LINUX=true
            shift
            ;;
        --skip-flatpak)
            SKIP_FLATPAK=true
            shift
            ;;
        --no-tag)
            NO_TAG=true
            shift
            ;;
        --build-only)
            BUILD_ONLY=true
            NO_TAG=true
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage
            exit 1
            ;;
    esac
done

cd "$PROJECT_ROOT"

# ------------------------------------------------------------------------------
# Helper functions
# ------------------------------------------------------------------------------
step() {
    echo ""
    echo "==> $1"
}

ok() {
    echo "  [OK]   $1"
}

warn() {
    echo "  [WARN] $1" >&2
}

fail() {
    echo "  [FAIL] $1" >&2
    exit 1
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || fail "Required command not found: $1"
}

# Pass the GitLab token to curl via stdin (--config -) instead of command-line
# arguments so the secret is not exposed in process listings (/proc/*/cmdline).
gitlab_curl() {
    local escaped_token="${GITLAB_TOKEN//\\/\\\\}"
    escaped_token="${escaped_token//\"/\\\"}"
    printf 'header = "PRIVATE-TOKEN: %s"\n' "$escaped_token" | curl --config - "$@"
}

# ------------------------------------------------------------------------------
# 1. Determine current & next version
# ------------------------------------------------------------------------------
require_cmd git
require_cmd python3

PUBSPEC_LINE="$(grep -E '^version:[[:space:]]*' "$PUBSPEC" | head -n 1 || true)"
[[ -n "$PUBSPEC_LINE" ]] || fail "Could not find 'version:' in $PUBSPEC"

PUBSPEC_FULL="$(echo "$PUBSPEC_LINE" | sed -E 's/^version:[[:space:]]*([^[:space:]#]+).*/\1/')"
PUBSPEC_VER="${PUBSPEC_FULL%%+*}"
if [[ "$PUBSPEC_FULL" == *"+"* ]]; then
    CURRENT_BUILD_NUM="${PUBSPEC_FULL#*+}"
else
    CURRENT_BUILD_NUM="1"
fi

LATEST_TAG="$(git tag --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -n 1 || true)"
LATEST_TAG_VER="${LATEST_TAG#v}"

NEXT_VERSION_INFO="$(python3 - "$PUBSPEC_VER" "$LATEST_TAG_VER" "$CURRENT_BUILD_NUM" "$BUMP_KIND" "$OVERRIDE_VERSION" <<'PY'
import sys

pub_ver, tag_ver, build_num_str, bump_kind, override = sys.argv[1:6]

def parse(v):
    parts = v.strip().split(".")
    if len(parts) != 3 or not all(p.isdigit() for p in parts):
        return (0, 0, 0)
    return tuple(int(p) for p in parts)

base = max(parse(pub_ver), parse(tag_ver))
build_num = int(build_num_str) if build_num_str.isdigit() else 1

if override:
    ov = override.lstrip("v")
    if parse(ov) == (0, 0, 0) and ov != "0.0.0":
        sys.exit(f"Invalid --version '{override}'. Expected X.Y.Z (e.g. 1.0.2).")
    next_ver = ov
else:
    major, minor, patch = base
    if bump_kind == "major":
        next_ver = f"{major + 1}.0.0"
    elif bump_kind == "minor":
        next_ver = f"{major}.{minor + 1}.0"
    elif bump_kind == "patch":
        next_ver = f"{major}.{minor}.{patch + 1}"
    else:
        sys.exit(f"Invalid --bump '{bump_kind}'. Use patch, minor, or major.")

next_build = build_num + 1
print(f"{next_ver} {next_build}")
PY
)"

VERSION="$(echo "$NEXT_VERSION_INFO" | awk '{print $1}')"
BUILD_NUMBER="$(echo "$NEXT_VERSION_INFO" | awk '{print $2}')"
TAG="v${VERSION}"

# Generate release notes from commits since previous tag
if [[ -n "$LATEST_TAG" ]]; then
    CHANGELOG="$(git log "${LATEST_TAG}..HEAD" --no-merges --pretty=format:'- %s (%h)' || true)"
else
    CHANGELOG="$(git log -n 20 --no-merges --pretty=format:'- %s (%h)' || true)"
fi
if [[ -z "$CHANGELOG" ]]; then
    CHANGELOG="- Maintenance release ${TAG}"
fi

# Detect Flatpak builder command
FLATPAK_BUILDER_CMD=()
if command -v flatpak-builder >/dev/null 2>&1; then
    FLATPAK_BUILDER_CMD=(flatpak-builder)
elif command -v flatpak >/dev/null 2>&1 && flatpak info org.flatpak.Builder >/dev/null 2>&1; then
    FLATPAK_BUILDER_CMD=(flatpak run org.flatpak.Builder)
fi

step "Release Plan"
echo "  Previous tag:     ${LATEST_TAG:-<none>}"
echo "  pubspec.yaml:     ${PUBSPEC_FULL} -> ${VERSION}+${BUILD_NUMBER}"
echo "  New release tag:  ${TAG}"
echo "  GitLab project:   ${GITLAB_PROJECT} (${GITLAB_URL})"
echo "  Targets:"
echo "    - Android Universal + Split APKs: $([[ "$SKIP_APK" == true ]] && echo "skip" || echo "build")"
echo "    - Linux x64 tar.gz:               $([[ "$SKIP_LINUX" == true ]] && echo "skip" || echo "build")"
echo "    - Flatpak bundle:                 $([[ "$SKIP_FLATPAK" == true ]] && echo "skip" || ([[ ${#FLATPAK_BUILDER_CMD[@]} -gt 0 ]] && echo "build (${FLATPAK_BUILDER_CMD[*]})" || echo "MISSING flatpak-builder"))"
echo "  Upload to GitLab: $([[ "$BUILD_ONLY" == true ]] && echo "no (--build-only)" || echo "yes")"
echo ""
echo "  Changelog preview:"
echo "$CHANGELOG" | sed 's/^/    /'

if [[ "$DRY_RUN" == true ]]; then
    echo ""
    ok "Dry run complete. No files were modified."
    exit 0
fi

# Validate prerequisites before spending time compiling
if [[ "$BUILD_ONLY" == false && -z "$GITLAB_TOKEN" ]]; then
    fail "GITLAB_TOKEN is required to upload to GitLab. Export GITLAB_TOKEN='glpat-...' or pass --token, or use --build-only."
fi

if [[ "$SKIP_APK" == false || "$SKIP_LINUX" == false || "$SKIP_FLATPAK" == false ]]; then
    require_cmd flutter
    require_cmd go
fi
if [[ "$BUILD_ONLY" == false ]]; then
    require_cmd curl
fi
if [[ "$SKIP_FLATPAK" == false && ${#FLATPAK_BUILDER_CMD[@]} -eq 0 ]]; then
    fail "flatpak-builder not found (neither 'flatpak-builder' nor 'org.flatpak.Builder'). Install it or pass --skip-flatpak."
fi

# Check clean working tree if we are going to bump + tag
if [[ "$NO_TAG" == false ]]; then
    if [[ -n "$(git status --porcelain)" ]]; then
        fail "Working tree has uncommitted changes. Commit or stash them first (or pass --no-tag)."
    fi
    if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null; then
        fail "Git tag ${TAG} already exists locally. Pass --version X.Y.Z to pick another version."
    fi
fi

# ------------------------------------------------------------------------------
# 2. Bump version in pubspec.yaml, commit, and tag
# ------------------------------------------------------------------------------
if [[ "$NO_TAG" == false ]]; then
    step "Bumping pubspec.yaml to ${VERSION}+${BUILD_NUMBER} and tagging ${TAG}"
    python3 - "$PUBSPEC" "${VERSION}+${BUILD_NUMBER}" <<'PY'
import re, sys
path, new_ver = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()
updated, count = re.subn(r'^version:\s*\S+', f'version: {new_ver}', text, count=1, flags=re.MULTILINE)
if count != 1:
    sys.exit("Failed to update version in pubspec.yaml")
with open(path, "w", encoding="utf-8") as f:
    f.write(updated)
PY
    git add "$PUBSPEC"
    git commit -m "chore(release): bump version to ${TAG}"
    git tag -a "$TAG" -m "Release ${TAG}"
    ok "Created commit and tag ${TAG}"
fi

# ------------------------------------------------------------------------------
# 3. Build artifacts into dist/
# ------------------------------------------------------------------------------
mkdir -p "$DIST_DIR"
BUILT_FILES=()

# Track artifact specs as "local_path|display_name|direct_filepath|link_type"
ASSET_SPECS=()

# 3a. Android APKs (Universal + Split-per-ABI)
if [[ "$SKIP_APK" == false ]]; then
    if [[ "$SKIP_GO_ANDROID" == false ]]; then
        step "Building Android Go backend libraries (librclone_wrapper.so)"
        bash "$PROJECT_ROOT/scripts/build_go_android.sh"
        ok "Android Go libraries built"
    fi

    step "Building Android Universal APK (${VERSION}+${BUILD_NUMBER})"
    flutter build apk --release \
        --build-name="$VERSION" \
        --build-number="$BUILD_NUMBER"

    UNIVERSAL_SRC="$PROJECT_ROOT/build/app/outputs/flutter-apk/app-release.apk"
    UNIVERSAL_DST="$DIST_DIR/unifycloud-${VERSION}-android-universal.apk"
    [[ -f "$UNIVERSAL_SRC" ]] || fail "Expected universal APK not found: $UNIVERSAL_SRC"
    cp -f "$UNIVERSAL_SRC" "$UNIVERSAL_DST"
    BUILT_FILES+=("$UNIVERSAL_DST")
    ASSET_SPECS+=("${UNIVERSAL_DST}|UnifyCloud ${VERSION} Android Universal APK|/unifycloud-android-universal.apk|package")
    ok "Universal APK: $UNIVERSAL_DST"

    step "Building Android Split-per-ABI APKs (${VERSION}+${BUILD_NUMBER})"
    flutter build apk --release --split-per-abi \
        --build-name="$VERSION" \
        --build-number="$BUILD_NUMBER"

    for abi in arm64-v8a armeabi-v7a x86_64; do
        ABI_SRC="$PROJECT_ROOT/build/app/outputs/flutter-apk/app-${abi}-release.apk"
        if [[ -f "$ABI_SRC" ]]; then
            ABI_DST="$DIST_DIR/unifycloud-${VERSION}-android-${abi}.apk"
            cp -f "$ABI_SRC" "$ABI_DST"
            BUILT_FILES+=("$ABI_DST")
            ASSET_SPECS+=("${ABI_DST}|UnifyCloud ${VERSION} Android APK (${abi})|/unifycloud-android-${abi}.apk|package")
            ok "Split APK (${abi}): $ABI_DST"
        else
            warn "Split APK not found for ${abi}: $ABI_SRC"
        fi
    done
fi

# 3b. Linux x64 Release Bundle (also required by Flatpak)
if [[ "$SKIP_LINUX" == false || "$SKIP_FLATPAK" == false ]]; then
    step "Building Go CGO shared library for Linux (librclone_wrapper.so)"
    (
        cd "$PROJECT_ROOT/go_backend"
        go build -ldflags="-s -w" -buildmode=c-shared -o librclone_wrapper.so main.go
    )
    ok "Linux Go library built"

    step "Building Flutter Linux x64 Release (${VERSION}+${BUILD_NUMBER})"
    flutter build linux --release \
        --build-name="$VERSION" \
        --build-number="$BUILD_NUMBER"

    LINUX_BUNDLE_DIR="$PROJECT_ROOT/build/linux/x64/release/bundle"
    cp -f "$PROJECT_ROOT/go_backend/librclone_wrapper.so" "$LINUX_BUNDLE_DIR/lib/"
    ok "Flutter Linux bundle ready"

    if [[ "$SKIP_LINUX" == false ]]; then
        LINUX_ARCHIVE="$DIST_DIR/unifycloud-${VERSION}-linux-x64.tar.gz"
        tar -C "$LINUX_BUNDLE_DIR" -czf "$LINUX_ARCHIVE" .
        BUILT_FILES+=("$LINUX_ARCHIVE")
        ASSET_SPECS+=("${LINUX_ARCHIVE}|UnifyCloud ${VERSION} Linux Portable (x64 .tar.gz)|/unifycloud-linux-x64.tar.gz|package")
        ok "Linux archive: $LINUX_ARCHIVE"
    fi
fi

# 3c. Flatpak Standalone Bundle
if [[ "$SKIP_FLATPAK" == false ]]; then
    step "Building Flatpak standalone bundle (${VERSION})"
    FLATPAK_DIR="$PROJECT_ROOT/packaging/flatpak"
    FLATPAK_DST="$DIST_DIR/unifycloud-${VERSION}-x86_64.flatpak"
    (
        cd "$FLATPAK_DIR"
        "${FLATPAK_BUILDER_CMD[@]}" --force-clean build-dir dev.leonardobani.unifycloud.yml --repo=repo
        flatpak build-bundle repo "$FLATPAK_DST" dev.leonardobani.unifycloud
    )
    [[ -f "$FLATPAK_DST" ]] || fail "Expected Flatpak bundle not found: $FLATPAK_DST"
    BUILT_FILES+=("$FLATPAK_DST")
    ASSET_SPECS+=("${FLATPAK_DST}|UnifyCloud ${VERSION} Linux Flatpak (x86_64 .flatpak)|/unifycloud-x86_64.flatpak|package")
    ok "Flatpak bundle: $FLATPAK_DST"
fi

# 3d. Generate SHA-256 checksums
if [[ ${#BUILT_FILES[@]} -eq 0 ]]; then
    fail "No artifacts were built."
fi

step "Generating SHA-256 checksums"
CHECKSUM_FILE="$DIST_DIR/SHA256SUMS-linux-android.txt"
(
    cd "$DIST_DIR"
    BASENAMES=()
    for f in "${BUILT_FILES[@]}"; do
        BASENAMES+=("$(basename "$f")")
    done
    sha256sum "${BASENAMES[@]}" > "$(basename "$CHECKSUM_FILE")"
)
ASSET_SPECS+=("${CHECKSUM_FILE}|Linux & Android SHA-256 Checksums (SHA256SUMS-linux-android.txt)|/SHA256SUMS-linux-android.txt|other")
ok "Checksums: $CHECKSUM_FILE"

if [[ "$BUILD_ONLY" == true ]]; then
    step "Build complete (--build-only). Artifacts in $DIST_DIR:"
    ls -lh "$DIST_DIR"
    exit 0
fi

# ------------------------------------------------------------------------------
# 4. Push commit & tag to origin
# ------------------------------------------------------------------------------
if [[ "$NO_TAG" == false ]]; then
    step "Pushing branch and tag ${TAG} to origin"
    CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
    git push origin "$CURRENT_BRANCH"
    git push origin "$TAG"
    ok "Pushed ${CURRENT_BRANCH} and ${TAG}"
fi

# ------------------------------------------------------------------------------
# 5. Upload artifacts to GitLab Generic Package Registry & Create/Update Release
# ------------------------------------------------------------------------------
ENCODED_PROJECT="$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$GITLAB_PROJECT")"
ENCODED_TAG="$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$TAG")"
API_BASE="${GITLAB_URL%/}/api/v4/projects/${ENCODED_PROJECT}"
PACKAGE_BASE="${API_BASE}/packages/generic/unifycloud/${ENCODED_TAG}"

step "Uploading artifacts to GitLab Generic Package Registry (${TAG})"
UPLOADED_SPECS_JSON="$(python3 -c 'print("[]")')"

for spec in "${ASSET_SPECS[@]}"; do
    IFS='|' read -r local_path display_name direct_filepath link_type <<< "$spec"
    file_name="$(basename "$local_path")"
    encoded_file="$(python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$file_name")"
    upload_url="${PACKAGE_BASE}/${encoded_file}"

    echo "  -> Uploading ${file_name}..."
    gitlab_curl --fail --silent --show-error \
        --upload-file "$local_path" \
        "$upload_url" >/dev/null
    ok "Uploaded ${file_name}"

    UPLOADED_SPECS_JSON="$(python3 - "$UPLOADED_SPECS_JSON" "$display_name" "$upload_url" "$direct_filepath" "$link_type" <<'PY'
import json, sys
items = json.loads(sys.argv[1])
items.append({
    "name": sys.argv[2],
    "url": sys.argv[3],
    "filepath": sys.argv[4],
    "link_type": sys.argv[5],
})
print(json.dumps(items))
PY
)"
done

step "Creating or updating GitLab Release ${TAG}"
RELEASE_DESC="## UnifyCloud ${TAG}

### What's Changed
${CHANGELOG}"

HTTP_STATUS="$(gitlab_curl --silent --output /dev/null --write-out '%{http_code}' \
    "${API_BASE}/releases/${ENCODED_TAG}")"

if [[ "$HTTP_STATUS" != "200" ]]; then
    CREATE_PAYLOAD="$(python3 - "$TAG" "$RELEASE_DESC" "$UPLOADED_SPECS_JSON" <<'PY'
import json, sys
tag, desc, links_json = sys.argv[1], sys.argv[2], sys.argv[3]
payload = {
    "name": f"UnifyCloud {tag}",
    "tag_name": tag,
    "description": desc,
    "assets": {
        "links": json.loads(links_json),
    },
}
print(json.dumps(payload))
PY
)"
    gitlab_curl --fail --silent --show-error \
        --request POST \
        --header "Content-Type: application/json" \
        --data "$CREATE_PAYLOAD" \
        "${API_BASE}/releases" >/dev/null
    ok "Created GitLab Release ${TAG}"
else
    echo "  Release ${TAG} already exists; updating asset links idempotently..."
    EXISTING_LINKS="$(gitlab_curl --fail --silent --show-error \
        "${API_BASE}/releases/${ENCODED_TAG}/assets/links")"

    python3 - "$EXISTING_LINKS" "$UPLOADED_SPECS_JSON" "$API_BASE" "$ENCODED_TAG" <<'PY'
import json, os, sys, urllib.request

existing = json.loads(sys.argv[1])
specs = json.loads(sys.argv[2])
api_base = sys.argv[3]
encoded_tag = sys.argv[4]
token = os.environ["GITLAB_TOKEN"]

for spec in specs:
    for link in existing:
        if (link.get("direct_asset_url") or "").endswith(spec["filepath"]) or link.get("name") == spec["name"]:
            req = urllib.request.Request(
                f"{api_base}/releases/{encoded_tag}/assets/links/{link['id']}",
                method="DELETE",
                headers={"PRIVATE-TOKEN": token},
            )
            urllib.request.urlopen(req).read()

    data = json.dumps(spec).encode("utf-8")
    req = urllib.request.Request(
        f"{api_base}/releases/{encoded_tag}/assets/links",
        data=data,
        method="POST",
        headers={
            "PRIVATE-TOKEN": token,
            "Content-Type": "application/json",
        },
    )
    urllib.request.urlopen(req).read()
    print(f"  [OK]   Attached asset link: {spec['filepath']}")
PY
fi

step "Published ${TAG}!"
echo "  Release page: ${GITLAB_URL%/}/${GITLAB_PROJECT}/-/releases/${TAG}"
echo "  Permanent latest-release links:"
for spec in "${ASSET_SPECS[@]}"; do
    IFS='|' read -r _ _ direct_filepath _ <<< "$spec"
    echo "    ${GITLAB_URL%/}/${GITLAB_PROJECT}/-/releases/permalink/latest/downloads${direct_filepath}"
done
