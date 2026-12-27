#!/usr/bin/env bash
# ==============================================================================
# package_macos.sh
# Bundles librclone_wrapper.dylib into unifycloud.app, signs it (Developer ID
# when CI signing secrets are present, ad-hoc otherwise), creates .zip and .dmg
# release artifacts, and optionally notarizes + staples the .dmg.
#
# Compatible with macOS system Bash 3.2.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

VERSION=""
APP_PATH="$PROJECT_ROOT/build/macos/Build/Products/Release/unifycloud.app"
DYLIB_PATH="$PROJECT_ROOT/go_backend/librclone_wrapper.dylib"
DIST_DIR="$PROJECT_ROOT/dist"
ENTITLEMENTS="$PROJECT_ROOT/macos/Runner/Release.entitlements"

TMP_DIR=""
KEYCHAIN=""
ORIGINAL_KEYCHAINS=""

cleanup() {
    set +e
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
Usage: ./scripts/package_macos.sh --version <VERSION> [options]

Options:
  --version VERSION     Release version string (e.g. 2.1.0) [required]
  --app PATH            Path to built .app bundle
                        (default: build/macos/Build/Products/Release/unifycloud.app)
  --dylib PATH          Path to librclone_wrapper.dylib
                        (default: go_backend/librclone_wrapper.dylib)
  --dist DIR            Output directory (default: dist)
  -h, --help            Show this help message

Optional signing environment variables (hybrid mode):
  MACOS_CERT_BASE64            Developer ID .p12 (base64 text or GitLab File path)
  MACOS_CERT_PASSWORD          Password for MACOS_CERT_BASE64
  MACOS_SIGNING_IDENTITY       Explicit codesign identity (auto-detected if omitted)

Optional notarization environment variables (only used when signed):
  APPLE_NOTARY_KEY_BASE64      App Store Connect .p8 key (base64 text or File path)
  APPLE_NOTARY_KEY_ID          App Store Connect API Key ID
  APPLE_NOTARY_ISSUER_ID       App Store Connect API Issuer ID
  -- OR --
  APPLE_ID                     Apple ID email
  APPLE_TEAM_ID                Apple Developer Team ID
  APPLE_APP_SPECIFIC_PASSWORD  App-specific password for notarization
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
        --app)
            if [ $# -lt 2 ]; then
                echo "ERROR: --app requires a path." >&2
                exit 1
            fi
            APP_PATH="$2"
            shift 2
            ;;
        --dylib)
            if [ $# -lt 2 ]; then
                echo "ERROR: --dylib requires a path." >&2
                exit 1
            fi
            DYLIB_PATH="$2"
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

if [ -z "$VERSION" ]; then
    echo "ERROR: --version is required." >&2
    usage >&2
    exit 1
fi

if [ ! -d "$APP_PATH" ]; then
    echo "ERROR: App bundle not found at: $APP_PATH" >&2
    exit 1
fi

if [ ! -f "$DYLIB_PATH" ]; then
    echo "ERROR: Native library not found at: $DYLIB_PATH" >&2
    exit 1
fi

mkdir -p "$DIST_DIR"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/unifycloud-pkg-macos.XXXXXX")"

FRAMEWORKS_DIR="${APP_PATH}/Contents/Frameworks"
mkdir -p "$FRAMEWORKS_DIR"
echo "==> Embedding librclone_wrapper.dylib into ${FRAMEWORKS_DIR}..."
cp -f "$DYLIB_PATH" "${FRAMEWORKS_DIR}/librclone_wrapper.dylib"
chmod 755 "${FRAMEWORKS_DIR}/librclone_wrapper.dylib"

# Build and embed lightweight Swift tray supervisor as Contents/MacOS/unifycloud,
# moving the Flutter GUI runner to Contents/MacOS/unifycloud-ui.
MACOS_BIN_DIR="${APP_PATH}/Contents/MacOS"
SUPERVISOR_SRC="${PROJECT_ROOT}/macos/TraySupervisor/main.swift"
if [ -f "$SUPERVISOR_SRC" ]; then
    if [ ! -f "${MACOS_BIN_DIR}/unifycloud-ui" ] && [ -f "${MACOS_BIN_DIR}/unifycloud" ]; then
        mv "${MACOS_BIN_DIR}/unifycloud" "${MACOS_BIN_DIR}/unifycloud-ui"
    fi
    chmod 755 "${MACOS_BIN_DIR}/unifycloud-ui"

    UI_ARCHS="$(lipo -archs "${MACOS_BIN_DIR}/unifycloud-ui" 2>/dev/null || uname -m)"
    echo "==> Building lightweight macOS tray supervisor for arch(s): ${UI_ARCHS}"
    SUP_PARTS=""
    SUP_COUNT=0
    for arch in $UI_ARCHS; do
        part="${TMP_DIR}/unifycloud-supervisor-${arch}"
        xcrun --sdk macosx swiftc -swift-version 5 -O \
            -target "${arch}-apple-macos12.0" \
            -framework Cocoa \
            "$SUPERVISOR_SRC" \
            -o "$part"
        if [ -z "$SUP_PARTS" ]; then
            SUP_PARTS="$part"
        else
            SUP_PARTS="$SUP_PARTS $part"
        fi
        SUP_COUNT=$((SUP_COUNT + 1))
    done
    if [ "$SUP_COUNT" -gt 1 ]; then
        # shellcheck disable=SC2086
        lipo -create $SUP_PARTS -output "${MACOS_BIN_DIR}/unifycloud"
    else
        # shellcheck disable=SC2086
        cp -f $SUP_PARTS "${MACOS_BIN_DIR}/unifycloud"
    fi
    chmod 755 "${MACOS_BIN_DIR}/unifycloud"
fi

SIGNED_MODE=false
SIGN_IDENTITY=""

if [ -n "${MACOS_CERT_BASE64:-}" ] && [ -n "${MACOS_CERT_PASSWORD:-}" ]; then
    SIGNED_MODE=true
    echo "==> macOS signing credentials detected; using Developer ID signing mode."
    set +x

    CERT_FILE="${TMP_DIR}/macos_cert.p12"
    decode_secret_to_file "$MACOS_CERT_BASE64" "$CERT_FILE"

    KC_PASS="$(openssl rand -hex 24)"
    KEYCHAIN="${TMP_DIR}/build-macos-$$.keychain-db"

    ORIGINAL_KEYCHAINS="$(security list-keychains -d user | tr '\n' ' ')"
    security create-keychain -p "$KC_PASS" "$KEYCHAIN"
    security set-keychain-settings -lut 21600 "$KEYCHAIN"
    security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
    # shellcheck disable=SC2086
    eval "security list-keychains -d user -s \"$KEYCHAIN\" $ORIGINAL_KEYCHAINS"

    security import "$CERT_FILE" -k "$KEYCHAIN" -P "$MACOS_CERT_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security -A >/dev/null
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null

    if [ -n "${MACOS_SIGNING_IDENTITY:-}" ]; then
        SIGN_IDENTITY="$MACOS_SIGNING_IDENTITY"
    else
        IDENTITIES="$(security find-identity -v -p codesigning "$KEYCHAIN" || true)"
        SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1 || true)"
        if [ -z "$SIGN_IDENTITY" ]; then
            SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | sed -n 's/.*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        fi
    fi

    if [ -z "$SIGN_IDENTITY" ]; then
        echo "ERROR: No valid macOS codesigning identity found in imported certificate." >&2
        exit 1
    fi
    echo "==> Signing identity: ${SIGN_IDENTITY}"

    # Sign nested dylibs/so/frameworks inside Contents/Frameworks (deepest first)
    while IFS= read -r target; do
        [ -n "$target" ] || continue
        echo "--> Signing nested binary: $(basename "$target")"
        codesign --force --timestamp --options runtime --keychain "$KEYCHAIN" --sign "$SIGN_IDENTITY" "$target"
    done <<EOF
$(find "$FRAMEWORKS_DIR" -maxdepth 1 \( -name "*.dylib" -o -name "*.so" -o -name "*.framework" \) | sort)
EOF

    if [ -f "${MACOS_BIN_DIR}/unifycloud-ui" ]; then
        echo "--> Signing nested GUI runner: unifycloud-ui"
        codesign --force --timestamp --options runtime --keychain "$KEYCHAIN" \
            --entitlements "$ENTITLEMENTS" \
            --sign "$SIGN_IDENTITY" \
            "${MACOS_BIN_DIR}/unifycloud-ui"
    fi

    echo "--> Signing app bundle: ${APP_PATH}"
    codesign --force --timestamp --options runtime --keychain "$KEYCHAIN" \
        --entitlements "$ENTITLEMENTS" \
        --sign "$SIGN_IDENTITY" \
        "$APP_PATH"
else
    echo "==> Developer ID signing secrets not configured; using ad-hoc signing mode."
    codesign --force --sign - "${FRAMEWORKS_DIR}/librclone_wrapper.dylib"
    if [ -f "${MACOS_BIN_DIR}/unifycloud-ui" ]; then
        codesign --force --sign - --entitlements "$ENTITLEMENTS" "${MACOS_BIN_DIR}/unifycloud-ui"
    fi
    codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP_PATH"
fi

echo "==> Verifying app bundle signature..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

ZIP_PATH="${DIST_DIR}/unifycloud-${VERSION}-macos-universal.zip"
rm -f "$ZIP_PATH"
echo "==> Creating portable zip archive: ${ZIP_PATH}"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

DMG_STAGE="${TMP_DIR}/dmg-stage"
mkdir -p "$DMG_STAGE"
APP_BASENAME="$(basename "$APP_PATH")"
ditto "$APP_PATH" "${DMG_STAGE}/${APP_BASENAME}"
ln -s /Applications "${DMG_STAGE}/Applications"

DMG_PATH="${DIST_DIR}/unifycloud-${VERSION}-macos-universal.dmg"
rm -f "$DMG_PATH"
echo "==> Creating DMG installer: ${DMG_PATH}"
if ! hdiutil create -volname "UnifyCloud ${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"; then
    echo "==> Retrying hdiutil create after transient error..."
    sleep 3
    hdiutil create -volname "UnifyCloud ${VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"
fi

if [ "$SIGNED_MODE" = true ]; then
    echo "==> Signing DMG: ${DMG_PATH}"
    codesign --force --timestamp --keychain "$KEYCHAIN" --sign "$SIGN_IDENTITY" "$DMG_PATH"

    if [ -n "${APPLE_NOTARY_KEY_BASE64:-}" ] && [ -n "${APPLE_NOTARY_KEY_ID:-}" ] && [ -n "${APPLE_NOTARY_ISSUER_ID:-}" ]; then
        echo "==> Submitting DMG for notarization (App Store Connect API key)..."
        set +x
        NOTARY_KEY_FILE="${TMP_DIR}/notary_key.p8"
        decode_secret_to_file "$APPLE_NOTARY_KEY_BASE64" "$NOTARY_KEY_FILE"
        xcrun notarytool submit "$DMG_PATH" \
            --key "$NOTARY_KEY_FILE" \
            --key-id "$APPLE_NOTARY_KEY_ID" \
            --issuer "$APPLE_NOTARY_ISSUER_ID" \
            --wait
        echo "==> Stapling notarization ticket to DMG..."
        xcrun stapler staple "$DMG_PATH"
        xcrun stapler validate "$DMG_PATH"
    elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]; then
        echo "==> Submitting DMG for notarization (Apple ID)..."
        set +x
        xcrun notarytool submit "$DMG_PATH" \
            --apple-id "$APPLE_ID" \
            --team-id "$APPLE_TEAM_ID" \
            --password "$APPLE_APP_SPECIFIC_PASSWORD" \
            --wait
        echo "==> Stapling notarization ticket to DMG..."
        xcrun stapler staple "$DMG_PATH"
        xcrun stapler validate "$DMG_PATH"
    else
        echo "==> Notarization credentials not configured; skipping notarization."
    fi
fi

echo "✓ Packaged macOS artifacts:"
ls -lh "$ZIP_PATH" "$DMG_PATH"
