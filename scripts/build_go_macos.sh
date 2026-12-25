#!/usr/bin/env bash
# ==============================================================================
# build_go_macos.sh
# Compiles Go Rclone core backend into a macOS dynamic library (.dylib) and
# header (.h) for Apple Silicon (arm64), Intel (amd64), or universal binary.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
GO_BACKEND_DIR="$PROJECT_ROOT/go_backend"
MIN_MACOS_VERSION="12.0"

ARCH_MODE="universal"
OUTPUT_PATH="$GO_BACKEND_DIR/librclone_wrapper.dylib"
CHECK_ENV=false

TMP_DIR=""
cleanup() {
    if [ -n "$TMP_DIR" ] && [ -d "$TMP_DIR" ]; then
        rm -rf "$TMP_DIR"
    fi
}
trap cleanup EXIT

usage() {
    cat <<'EOF'
Usage: ./scripts/build_go_macos.sh [options]

Options:
  --check-env           Check macOS Go compilation prerequisites and exit
  --arch ARCH           Target architecture: universal | arm64 | amd64 (default: universal)
  --output PATH         Output .dylib path (default: go_backend/librclone_wrapper.dylib)
  -h, --help            Show this help message
EOF
}

check_env() {
    echo "=== Checking macOS Go compilation environment ==="
    local status=0
    if command -v go >/dev/null 2>&1; then
        echo "✓ Go compiler: $(go version)"
    else
        echo "✗ Go compiler not found on PATH"
        status=1
    fi

    if command -v xcrun >/dev/null 2>&1; then
        echo "✓ Xcode command line tools found"
        local sdk_path
        sdk_path=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)
        if [ -n "$sdk_path" ]; then
            echo "✓ macOS SDK found at: $sdk_path"
        else
            echo "⚠ macOS SDK (macosx) not found"
        fi
    else
        echo "⚠ xcrun not found (macOS / Xcode required to compile for macOS)"
    fi

    if command -v lipo >/dev/null 2>&1; then
        echo "✓ lipo found: $(command -v lipo)"
    else
        echo "⚠ lipo not found (required for universal binaries)"
    fi

    if command -v install_name_tool >/dev/null 2>&1; then
        echo "✓ install_name_tool found: $(command -v install_name_tool)"
    else
        echo "⚠ install_name_tool not found (required to set @rpath install name)"
    fi
    return "$status"
}

build_macos_arch() {
    local goarch="$1"
    local output_file="$2"
    local clang_arch="$goarch"
    if [ "$goarch" = "amd64" ]; then
        clang_arch="x86_64"
    fi

    local clang_path
    clang_path="$(xcrun --sdk macosx --find clang)"
    local sdk_path
    sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
    local arch_flags="-arch ${clang_arch} -mmacosx-version-min=${MIN_MACOS_VERSION} -isysroot ${sdk_path}"

    echo "--> Compiling macOS librclone_wrapper.dylib (${goarch} / ${clang_arch}, min macOS ${MIN_MACOS_VERSION})..."
    (
        cd "$GO_BACKEND_DIR"
        export CGO_ENABLED=1
        export GOOS=darwin
        export GOARCH="$goarch"
        export CC="$clang_path"
        export CGO_CFLAGS="$arch_flags"
        export CGO_LDFLAGS="$arch_flags"

        go build -ldflags="-s -w" -buildmode=c-shared -o "$output_file" .
    )
}

while [ $# -gt 0 ]; do
    case "$1" in
        --check-env)
            CHECK_ENV=true
            shift
            ;;
        --arch)
            if [ $# -lt 2 ]; then
                echo "ERROR: --arch requires a value (universal, arm64, or amd64)." >&2
                exit 1
            fi
            ARCH_MODE="$2"
            shift 2
            ;;
        --output)
            if [ $# -lt 2 ]; then
                echo "ERROR: --output requires a file path." >&2
                exit 1
            fi
            OUTPUT_PATH="$2"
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

if [ "$CHECK_ENV" = true ]; then
    check_env
    exit $?
fi

case "$ARCH_MODE" in
    universal|arm64|amd64)
        ;;
    *)
        echo "ERROR: Invalid --arch '${ARCH_MODE}'. Expected universal, arm64, or amd64." >&2
        exit 1
        ;;
esac

if ! command -v go >/dev/null 2>&1; then
    echo "ERROR: Go compiler not found on PATH." >&2
    exit 1
fi

if ! command -v xcrun >/dev/null 2>&1; then
    echo "⚠ macOS and Xcode tools (xcrun) are required to compile Go for macOS." >&2
    echo "Run this script on a macOS host or GitLab SaaS macOS runner." >&2
    exit 1
fi

# Resolve output path cleanly relative to caller cwd if needed
OUTPUT_DIR="$(cd "$(dirname "$OUTPUT_PATH")" 2>/dev/null && pwd || true)"
if [ -z "$OUTPUT_DIR" ]; then
    mkdir -p "$(dirname "$OUTPUT_PATH")"
    OUTPUT_DIR="$(cd "$(dirname "$OUTPUT_PATH")" && pwd)"
fi
OUTPUT_BASENAME="$(basename "$OUTPUT_PATH")"
OUTPUT_PATH="${OUTPUT_DIR}/${OUTPUT_BASENAME}"
OUTPUT_STEM="${OUTPUT_BASENAME%.dylib}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/unifycloud-go-macos.XXXXXX")"

if [ "$ARCH_MODE" = "universal" ]; then
    if ! command -v lipo >/dev/null 2>&1; then
        echo "ERROR: lipo is required to build a universal binary." >&2
        exit 1
    fi
    ARM64_DYLIB="${TMP_DIR}/librclone_wrapper_arm64.dylib"
    AMD64_DYLIB="${TMP_DIR}/librclone_wrapper_amd64.dylib"

    build_macos_arch "arm64" "$ARM64_DYLIB"
    build_macos_arch "amd64" "$AMD64_DYLIB"

    echo "--> Combining arm64 and amd64 slices with lipo..."
    lipo -create "$ARM64_DYLIB" "$AMD64_DYLIB" -output "$OUTPUT_PATH"

    if [ -f "${TMP_DIR}/librclone_wrapper_arm64.h" ] && [ "$OUTPUT_DIR" = "$GO_BACKEND_DIR" ]; then
        cp -f "${TMP_DIR}/librclone_wrapper_arm64.h" "${OUTPUT_DIR}/${OUTPUT_STEM}.h"
    fi
else
    SINGLE_DYLIB="${TMP_DIR}/librclone_wrapper_${ARCH_MODE}.dylib"
    build_macos_arch "$ARCH_MODE" "$SINGLE_DYLIB"
    cp -f "$SINGLE_DYLIB" "$OUTPUT_PATH"

    if [ -f "${TMP_DIR}/librclone_wrapper_${ARCH_MODE}.h" ] && [ "$OUTPUT_DIR" = "$GO_BACKEND_DIR" ]; then
        cp -f "${TMP_DIR}/librclone_wrapper_${ARCH_MODE}.h" "${OUTPUT_DIR}/${OUTPUT_STEM}.h"
    fi
fi

chmod 755 "$OUTPUT_PATH"

if command -v install_name_tool >/dev/null 2>&1; then
    install_name_tool -id "@rpath/librclone_wrapper.dylib" "$OUTPUT_PATH"
else
    echo "ERROR: install_name_tool not found; cannot set @rpath install name." >&2
    exit 1
fi

echo "✓ Built macOS library: $OUTPUT_PATH"
if command -v lipo >/dev/null 2>&1; then
    lipo -info "$OUTPUT_PATH"
fi
echo "=== macOS Go compilation finished successfully! ==="
