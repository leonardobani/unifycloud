#!/usr/bin/env bash
set -e

# ==============================================================================
# UnifyCloud Flatpak Packaging Script
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

echo "==> [1/4] Building Go CGO shared library (librclone_wrapper.so)..."
cd "$PROJECT_ROOT/go_backend"
go build -ldflags="-s -w" -buildmode=c-shared -o librclone_wrapper.so .

echo "==> [2/4] Building Flutter Linux Release bundle..."
cd "$PROJECT_ROOT"
flutter build linux --release

echo "==> [3/4] Ensuring librclone_wrapper.so is in the Linux bundle..."
cp -f "$PROJECT_ROOT/go_backend/librclone_wrapper.so" "$PROJECT_ROOT/build/linux/x64/release/bundle/lib/"

echo "==> [4/4] Verifying Flatpak tools..."
cd "$SCRIPT_DIR"

BUILDER_CMD=()
if command -v flatpak-builder &> /dev/null; then
    BUILDER_CMD=(flatpak-builder --disable-rofiles-fuse)
elif command -v flatpak &> /dev/null && flatpak info org.flatpak.Builder &> /dev/null; then
    BUILDER_CMD=(flatpak run org.flatpak.Builder --disable-rofiles-fuse)
else
    echo "----------------------------------------------------------------------"
    echo "ERRORE: né 'flatpak-builder' né 'org.flatpak.Builder' sono installati."
    echo ""
    echo "Per installare org.flatpak.Builder via Flatpak (consigliato):"
    echo "  flatpak install --user flathub org.flatpak.Builder"
    echo ""
    echo "Oppure installa il pacchetto di sistema:"
    echo "  Fedora: sudo dnf install flatpak-builder"
    echo "  Ubuntu/Debian: sudo apt install flatpak-builder"
    echo "----------------------------------------------------------------------"
    exit 1
fi

echo "==> Compilazione e installazione Flatpak con: ${BUILDER_CMD[*]}"
"${BUILDER_CMD[@]}" --user --install --force-clean build-dir dev.leonardobani.unifycloud.yml --repo=repo

echo "==> Creazione bundle esportabile standalone (unifycloud-x86_64.flatpak)..."
flatpak build-bundle --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo repo unifycloud-x86_64.flatpak dev.leonardobani.unifycloud
rm -rf build-dir

echo "==> Successo! Pacchetto Flatpak pronto:"
echo "    - Installato localmente nell'ambiente Flatpak utente: flatpak run dev.leonardobani.unifycloud"
echo "    - File bundle autonomo generato: $SCRIPT_DIR/unifycloud-x86_64.flatpak"

