#!/bin/bash
set -euo pipefail

APP_NAME="agent-panda"
APP_VERSION="2.6.0"
BUILD_NUMBER="6"
BUNDLE_ID="com.msyu.AgentDock"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DESTINATION="${PROJECT_DIR}/${APP_NAME}.app"
SDK_PATH="${SDKROOT:-$(xcrun --show-sdk-path)}"
ARCHS=("$(uname -m)")
if [ "${1:-}" = "--universal" ]; then
    ARCHS=(arm64 x86_64)
elif [ -n "${1:-}" ]; then
    echo "Usage: $0 [--universal]" >&2
    exit 2
fi

echo "Building ${APP_NAME} v${APP_VERSION} (${ARCHS[*]}, release) with swiftc..."
cd "${PROJECT_DIR}"

STAGE="$(mktemp -d "${PROJECT_DIR}/.agentdock-build.XXXXXX")"
APP_BUNDLE="${STAGE}/${APP_NAME}.app"
PREVIOUS="${STAGE}/previous.app"
cleanup() {
    if [ -d "${PREVIOUS}" ] && [ ! -e "${DESTINATION}" ]; then
        mv "${PREVIOUS}" "${DESTINATION}" || return
    fi
    rm -rf "${STAGE}"
}
trap cleanup EXIT
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"
cp -R "${PROJECT_DIR}/Sources/AgentDock/Resources/Companion" "${APP_BUNDLE}/Contents/Resources/Companion"

SWIFT_FILES=()
while IFS= read -r -d '' file; do
    SWIFT_FILES+=("$file")
done < <(find "${PROJECT_DIR}/Sources/AgentDock" -name '*.swift' -print0 | sort -z)

BINARIES=()
for TARGET_ARCH in "${ARCHS[@]}"; do
    BINARY="${STAGE}/${APP_NAME}-${TARGET_ARCH}"
    echo "Compiling ${TARGET_ARCH}..."
    swiftc \
    -O \
    -parse-as-library \
    -swift-version 5 \
    -target "${TARGET_ARCH}-apple-macosx14.0" \
    -sdk "${SDK_PATH}" \
    -framework SwiftUI \
    -framework AppKit \
    -framework Foundation \
    -framework Carbon \
    -framework ApplicationServices \
    -framework UniformTypeIdentifiers \
    -o "${BINARY}" \
    "${SWIFT_FILES[@]}"
    BINARIES+=("${BINARY}")
done

if [ "${#BINARIES[@]}" -gt 1 ]; then
    lipo -create "${BINARIES[@]}" -output "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
else
    mv "${BINARIES[0]}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Embed pre-built macOS AppIcon.icns if present
ICON_KEY=""
if [ -f "${PROJECT_DIR}/assets/AppIcon.icns" ]; then
    cp "${PROJECT_DIR}/assets/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
    ICON_KEY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
fi

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
${ICON_KEY}
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>AI 채팅 탭을 감지하고, 앱과 창을 전환하며, 요청한 세션을 Terminal에서 실행합니다.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --strict "${APP_BUNDLE}"
if [ -e "${DESTINATION}" ]; then
    mv "${DESTINATION}" "${PREVIOUS}"
fi
mv "${APP_BUNDLE}" "${DESTINATION}"
echo "Done! Built: ${DESTINATION}"
