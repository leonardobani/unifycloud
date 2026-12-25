#!/usr/bin/env bash
# ==============================================================================
# package_ios.sh
# Builds Flutter iOS release app, verifies embedded Go FFI symbols were not
# dead-stripped, and packages either:
#   - Signed .ipa (via xcodebuild archive + exportArchive) when Apple signing
#     CI secrets are configured, OR
#   - Unsigned sideloadable .ipa (Payload/Runner.app zip) by default.
#
# Compatible with macOS system Bash 3.2.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_ID="dev.leonardobani.unifycloud"

VERSION=""
BUILD_NUMBER=""
DIST_DIR="$PROJECT_ROOT/dist"
DART_DEFINES=()

TMP_DIR=""
KEYCHAIN=""
ORIGINAL_KEYCHAINS=""
INSTALLED_PROFILE=""

cleanup() {
    set +e
    if [ -n "$INSTALLED_PROFILE" ] && [ -f "$INSTALLED_PROFILE" ]; then
        rm -f "$INSTALLED_PROFILE"
    fi
    if [ -n "$KEYCHAIN" ]; then
        if [ -n "$ORIGINAL_KEYCHAINS" ]; then
            # shellcheck disable=SC2086
            eval "security list-keychains -d user -s $ORIGINAL_KEYCHAINS" >/dev/null 2>&1 || true
        fi
        security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true
    fi
    if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT

usage() {
    cat <<'EOF'
Usage: ./scripts/package_ios.sh --version <VERSION> --build-number <NUM> [options] [-- <dart-define flags...>]

Options:
  --version VERSION         Release version string (e.g. 2.1.0) [required]
  --build-number NUM        Build number string (e.g. 5) [required]
  --dist DIR                Output directory (default: dist)
  --dart-define=...         Forwarded to flutter build ios
  -h, --help                Show this help message

Optional signing environment variables (hybrid mode):
  IOS_CERT_BASE64                 Distribution .p12 (base64 text or GitLab File path)
  IOS_CERT_PASSWORD               Password for IOS_CERT_BASE64
  IOS_PROVISIONING_PROFILE_BASE64 .mobileprovision (base64 text or GitLab File path)
  IOS_SIGNING_IDENTITY            Explicit codesign identity (auto-detected if omitted)
  IOS_EXPORT_METHOD               Export method (default: app-store-connect)
EOF
}

decode_secret_to_file() {
    local secret_val="$1"
    local dest_path="$2"
    set +x
    if [ -f "$secret_val" ]; then
        if tr -d '[:space:]' < "$secret_val" | base64 -d > "$dest_path" 2>/dev/null && [ -s "$dest_path" ]; then
            true
        elif tr -d '[:space:]' < "$secret_val" | base64 -D > "$dest_path" 2>/dev/null && [ -s "$dest_path" ]; then
            true
        else
            cp -f "$secret_val" "$dest_path"
        fi
    else
        if printf '%s' "$secret_val" | tr -d '[:space:]' | base64 -d > "$dest_path" 2>/dev/null && [ -s "$dest_path" ]; then
            true
        else
            printf '%s' "$secret_val" | tr -d '[:space:]' | base64 -D > "$dest_path"
        fi
    fi
    chmod 600 "$dest_path"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            if [ $# -lt 2 ]; then
                echo "ERROR: --version requires a value." >&2
                exit 1
            fi
            VERSION="$2"
            shift 2
            ;;
        --build-number)
            if [ $# -lt 2 ]; then
                echo "ERROR: --build-number requires a value." >&2
                exit 1
            fi
            BUILD_NUMBER="$2"
            shift 2
            ;;
        --dist)
            if [ $# -lt 2 ]; then
                echo "ERROR: --dist requires a directory path." >&2
                exit 1
            fi
            DIST_DIR="$2"
            shift 2
            ;;
        --dart-define=*)
            DART_DEFINES+=("$1")
            shift
            ;;
        --dart-define)
            if [ $# -lt 2 ]; then
                echo "ERROR: --dart-define requires KEY=VALUE." >&2
                exit 1
            fi
            DART_DEFINES+=("--dart-define=$2")
            shift 2
            ;;
        --)
            shift
            while [ $# -gt 0 ]; do
                DART_DEFINES+=("$1")
                shift
            done
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [ -z "$VERSION" ] || [ -z "$BUILD_NUMBER" ]; then
    echo "ERROR: Both --version and --build-number are required." >&2
    usage >&2
    exit 1
fi

IOS_LIB="$PROJECT_ROOT/ios/Libraries/librclone_wrapper.a"
if [ ! -f "$IOS_LIB" ]; then
    echo "ERROR: Missing iOS static library: $IOS_LIB" >&2
    echo "Run 'bash scripts/build_go_ios.sh' first." >&2
    exit 1
fi

mkdir -p "$DIST_DIR"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/unifycloud-pkg-ios.XXXXXX")"

echo "==> Building Flutter iOS release (${VERSION}+${BUILD_NUMBER}, --no-codesign)..."
cd "$PROJECT_ROOT"
flutter build ios --release --no-codesign \
    --build-name="$VERSION" \
    --build-number="$BUILD_NUMBER" \
    ${DART_DEFINES[@]+"${DART_DEFINES[@]}"}

RUNNER_APP="$PROJECT_ROOT/build/ios/iphoneos/Runner.app"
RUNNER_BIN="$RUNNER_APP/Runner"
if [ ! -f "$RUNNER_BIN" ]; then
    echo "ERROR: Expected iOS Runner binary not found: $RUNNER_BIN" >&2
    exit 1
fi

echo "==> Verifying exported Go FFI symbols in Runner binary..."
if ! nm -gU "$RUNNER_BIN" | grep -q "FreeString"; then
    echo "ERROR: Go FFI symbol 'FreeString' not found in ${RUNNER_BIN}!" >&2
    echo "Check DEAD_CODE_STRIPPING=NO, STRIP_STYLE=non-global, and -Wl,-force_load in ios/Flutter/Release.xcconfig." >&2
    exit 1
fi
echo "✓ Verified Go FFI symbol 'FreeString' is exported in Runner binary."

if [ -n "${IOS_CERT_BASE64:-}" ] && [ -n "${IOS_CERT_PASSWORD:-}" ] && [ -n "${IOS_PROVISIONING_PROFILE_BASE64:-}" ]; then
    echo "==> iOS signing credentials detected; archiving and exporting signed .ipa..."
    set +x

    CERT_FILE="${TMP_DIR}/ios_cert.p12"
    PROFILE_FILE="${TMP_DIR}/ios_profile.mobileprovision"
    PROFILE_PLIST="${TMP_DIR}/ios_profile.plist"
    decode_secret_to_file "$IOS_CERT_BASE64" "$CERT_FILE"
    decode_secret_to_file "$IOS_PROVISIONING_PROFILE_BASE64" "$PROFILE_FILE"

    KC_PASS="$(openssl rand -hex 24)"
    KEYCHAIN="${TMP_DIR}/build-ios-$$.keychain-db"

    ORIGINAL_KEYCHAINS="$(security list-keychains -d user | tr '\n' ' ')"
    security create-keychain -p "$KC_PASS" "$KEYCHAIN"
    security set-keychain-settings -lut 21600 "$KEYCHAIN"
    security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
    # shellcheck disable=SC2086
    eval "security list-keychains -d user -s \"$KEYCHAIN\" $ORIGINAL_KEYCHAINS"

    security import "$CERT_FILE" -k "$KEYCHAIN" -P "$IOS_CERT_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security -A >/dev/null
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null

    security cms -D -i "$PROFILE_FILE" > "$PROFILE_PLIST"
    PROFILE_UUID="$(/usr/libexec/PlistBuddy -c "Print :UUID" "$PROFILE_PLIST")"
    PROFILE_NAME="$(/usr/libexec/PlistBuddy -c "Print :Name" "$PROFILE_PLIST")"
    TEAM_ID="$(/usr/libexec/PlistBuddy -c "Print :TeamIdentifier:0" "$PROFILE_PLIST")"

    PROFILE_DIR="${HOME}/Library/MobileDevice/Provisioning Profiles"
    mkdir -p "$PROFILE_DIR"
    INSTALLED_PROFILE="${PROFILE_DIR}/${PROFILE_UUID}.mobileprovision"
    cp -f "$PROFILE_FILE" "$INSTALLED_PROFILE"

    if [ -n "${IOS_SIGNING_IDENTITY:-}" ]; then
        SIGN_IDENTITY="$IOS_SIGNING_IDENTITY"
    else
        IDENTITIES="$(security find-identity -v -p codesigning "$KEYCHAIN" || true)"
        SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(Apple Distribution:[^"]*\)".*/\1/p' | head -n 1 || true)"
        if [ -z "$SIGN_IDENTITY" ]; then
            SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(iPhone Distribution:[^"]*\)".*/\1/p' | head -n 1 || true)"
        fi
        if [ -z "$SIGN_IDENTITY" ]; then
            SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        fi
    fi

    if [ -z "$SIGN_IDENTITY" ]; then
        echo "ERROR: No valid iOS codesigning identity found in imported certificate." >&2
        exit 1
    fi

    EXPORT_METHOD="${IOS_EXPORT_METHOD:-app-store-connect}"
    ARCHIVE_PATH="${TMP_DIR}/Runner.xcarchive"
    EXPORT_DIR="${TMP_DIR}/export"
    EXPORT_OPTIONS_PLIST="${TMP_DIR}/ExportOptions.plist"
    mkdir -p "$EXPORT_DIR"

    echo "==> Team ID: ${TEAM_ID} | Profile: ${PROFILE_NAME} | Method: ${EXPORT_METHOD}"
    echo "==> Signing identity: ${SIGN_IDENTITY}"

    xcodebuild \
        -workspace "$PROJECT_ROOT/ios/Runner.xcworkspace" \
        -scheme Runner \
        -configuration Release \
        -sdk iphoneos \
        -archivePath "$ARCHIVE_PATH" \
        archive \
        CODE_SIGN_STYLE=Manual \
        DEVELOPMENT_TEAM="$TEAM_ID" \
        PROVISIONING_PROFILE_SPECIFIER="$PROFILE_NAME" \
        CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
        OTHER_CODE_SIGN_FLAGS="--keychain $KEYCHAIN"

    python3 - "$EXPORT_OPTIONS_PLIST" "$EXPORT_METHOD" "$TEAM_ID" "$SIGN_IDENTITY" "$BUNDLE_ID" "$PROFILE_NAME" <<'PY'
import plistlib, sys

out_path, method, team_id, cert, bundle_id, profile_name = sys.argv[1:7]
data = {
    "method": method,
    "signingStyle": "manual",
    "teamID": team_id,
    "signingCertificate": cert,
    "provisioningProfiles": {
        bundle_id: profile_name,
    },
}
with open(out_path, "wb") as f:
    plistlib.dump(data, f)
PY

    xcodebuild -exportArchive \
        -archivePath "$ARCHIVE_PATH" \
        -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
        -exportPath "$EXPORT_DIR"

    EXPORTED_IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name "*.ipa" | head -n 1 || true)"
    if [ -z "$EXPORTED_IPA" ] || [ ! -f "$EXPORTED_IPA" ]; then
        echo "ERROR: xcodebuild -exportArchive did not produce an .ipa in ${EXPORT_DIR}." >&2
        exit 1
    fi

    IPA_PATH="${DIST_DIR}/unifycloud-${VERSION}-ios.ipa"
    cp -f "$EXPORTED_IPA" "$IPA_PATH"
    echo "✓ Packaged signed iOS IPA: ${IPA_PATH}"
    ls -lh "$IPA_PATH"
else
    echo "==> iOS signing secrets not configured; packaging unsigned .ipa for sideloading (AltStore / Sideloadly / TrollStore)."
    STAGE_DIR="${TMP_DIR}/ipa-stage"
    mkdir -p "${STAGE_DIR}/Payload"
    cp -R "$RUNNER_APP" "${STAGE_DIR}/Payload/Runner.app"

    IPA_PATH="${DIST_DIR}/unifycloud-${VERSION}-ios-unsigned.ipa"
    rm -f "$IPA_PATH"
    (
        cd "$STAGE_DIR"
        zip -qry "$IPA_PATH" Payload
    )
    echo "✓ Packaged unsigned iOS IPA: ${IPA_PATH}"
    ls -lh "$IPA_PATH"
fi
