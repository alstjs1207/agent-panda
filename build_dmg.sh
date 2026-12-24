#!/bin/bash
set -euo pipefail

APP_NAME="agent-panda"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_BUNDLE="${PROJECT_DIR}/${APP_NAME}.app"

# 1. Build fresh .app bundle first
if [ "${1:-}" != "--skip-build" ]; then
  "${PROJECT_DIR}/build_app.sh" --universal
fi
codesign --verify --strict "${APP_BUNDLE}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_BUNDLE}/Contents/Info.plist")"
DMG_OUT="${PROJECT_DIR}/${APP_NAME}-${VERSION}.dmg"
lipo -verify_arch arm64 x86_64 "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# 2. Prepare clean DMG staging folder (agent-panda.app + /Applications symlink)
TEMP_DIR="$(mktemp -d "${PROJECT_DIR}/.agentdock-dmg.XXXXXX")"
trap 'rm -rf "${TEMP_DIR}"' EXIT
DMG_STAGE="${TEMP_DIR}/volume"
DMG_TEMP="${TEMP_DIR}/${APP_NAME}-${VERSION}.dmg"
mkdir -p "${DMG_STAGE}"
cp -R "${APP_BUNDLE}" "${DMG_STAGE}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGE}/Applications"

# 3. Create compressed macOS installer DMG (UDZO)
echo "Creating macOS installer DMG: ${DMG_OUT}..."
if ! hdiutil create \
  -volname "${APP_NAME} Installer" \
  -srcfolder "${DMG_STAGE}" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "${DMG_TEMP}"; then
  # HFS images can also be generated without attaching a writable disk device.
  rm -f "${DMG_TEMP}"
  hdiutil makehybrid -hfs -hfs-volume-name "${APP_NAME} Installer" \
    -o "${TEMP_DIR}/hybrid.dmg" "${DMG_STAGE}"
  hdiutil convert "${TEMP_DIR}/hybrid.dmg" -format UDZO -imagekey zlib-level=9 -o "${DMG_TEMP}"
fi

hdiutil verify "${DMG_TEMP}"
mv -f "${DMG_TEMP}" "${DMG_OUT}"
ls -lh "${DMG_OUT}"
echo "Done! Built DMG: ${DMG_OUT}"
