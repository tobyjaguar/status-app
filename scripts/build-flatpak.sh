#!/usr/bin/env bash
# Build script for Status Desktop Flatpak
set -eo pipefail

GIT_ROOT=$(cd "${BASH_SOURCE%/*}" && git rev-parse --show-toplevel)
cd "$GIT_ROOT"

# Configuration (can be overridden via environment)
FLATPAK_MANIFEST="${FLATPAK_MANIFEST:-app.status.desktop.yml}"
FLATPAK_BUILD_DIR="${FLATPAK_BUILD_DIR:-tmp/flatpak-build}"
FLATPAK_REPO_DIR="${FLATPAK_REPO_DIR:-tmp/flatpak-repo}"
OUTPUT_PATH="${STATUS_CLIENT_FLATPAK:-pkg/status-desktop.flatpak}"
QT_SOURCE="${QTDIR:-/opt/qt/6.9.2/gcc_64}"

echo "=== Status Desktop Flatpak Build ==="
echo "Qt source: ${QT_SOURCE}"
echo "Output:    ${OUTPUT_PATH}"

# Validate prerequisites
[[ -f "bin/nim_status_client" ]] || { echo "ERROR: bin/nim_status_client not found. Run 'make nim_status_client' first."; exit 1; }
[[ -d "${QT_SOURCE}" ]] || { echo "ERROR: Qt not found at ${QT_SOURCE}"; exit 1; }

# Clean and prepare
rm -rf "${FLATPAK_BUILD_DIR}" "${FLATPAK_REPO_DIR}" qt-libs native-libs sys-libs
mkdir -p "$(dirname "${OUTPUT_PATH}")" qt-libs/{lib,plugins,qml,libexec,resources,translations} native-libs sys-libs

# Bundle Qt
echo "Bundling Qt..."
cp -P "${QT_SOURCE}"/lib/libQt6*.so* "${QT_SOURCE}"/lib/libicu*.so* qt-libs/lib/ 2>/dev/null || true
cp -r "${QT_SOURCE}"/plugins/* qt-libs/plugins/
cp -r "${QT_SOURCE}"/qml/* qt-libs/qml/
cp "${QT_SOURCE}"/libexec/QtWebEngineProcess qt-libs/libexec/
cp "${QT_SOURCE}"/resources/* qt-libs/resources/
cp -r "${QT_SOURCE}"/translations/qtwebengine_locales qt-libs/translations/
echo "  Qt size: $(du -sh qt-libs | cut -f1)"

# Bundle native libraries (status-go is required, others are optional)
echo "Bundling native libraries..."
cp -P vendor/status-go/build/bin/libstatus.so* native-libs/
cp -P "${STATUSKEYCARDGO:-vendor/status-keycard-go/build/libkeycard/libkeycard.so}" native-libs/ 2>/dev/null || true
cp -P "${NIM_SDS_SOURCE_DIR:-.}/build/libsds.so" native-libs/ 2>/dev/null || true
echo "  Native libs: $(ls native-libs/)"

# Bundle system libraries (from Ubuntu 22.04 build environment)
echo "Bundling system libraries..."
cp -P /usr/lib/x86_64-linux-gnu/libgssapi_krb5.so* \
      /usr/lib/x86_64-linux-gnu/libkrb5.so* \
      /usr/lib/x86_64-linux-gnu/libk5crypto.so* \
      /usr/lib/x86_64-linux-gnu/libkrb5support.so* \
      /usr/lib/x86_64-linux-gnu/libcom_err.so* \
      /usr/lib/x86_64-linux-gnu/libkeyutils.so* \
      /usr/lib/x86_64-linux-gnu/libgst*.so* \
      sys-libs/ 2>/dev/null || true
cp -P /usr/local/lib/x86_64-linux-gnu/libpcsclite*.so* sys-libs/ 2>/dev/null || true
cp -r /usr/lib/x86_64-linux-gnu/nss sys-libs/ 2>/dev/null || true
cp -r /usr/lib/x86_64-linux-gnu/gstreamer-1.0 sys-libs/ 2>/dev/null || true
echo "  System libs size: $(du -sh sys-libs | cut -f1)"

# Build Flatpak
echo "Building Flatpak..."
flatpak-builder \
  --force-clean \
  --disable-rofiles-fuse \
  --disable-cache \
  --repo="${FLATPAK_REPO_DIR}" \
  --jobs="$(nproc)" \
  "${FLATPAK_BUILD_DIR}" \
  "${FLATPAK_MANIFEST}"

# Create bundle
echo "Creating bundle..."
flatpak build-bundle "${FLATPAK_REPO_DIR}" "${OUTPUT_PATH}" app.status.desktop

echo ""
echo "=== Build Complete ==="
ls -lh "${OUTPUT_PATH}"

# Optional signing
if [[ -n "${LINUX_GPG_PRIVATE_KEY_FILE}" ]]; then
  echo "Signing..."
  "${GIT_ROOT}/scripts/sign-linux-file.sh" "${OUTPUT_PATH}"
fi

echo ""
echo "Install: flatpak install --user ${OUTPUT_PATH}"
echo "Run:     flatpak run app.status.desktop"
