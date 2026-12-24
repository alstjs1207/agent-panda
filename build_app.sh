#!/bin/bash
set -euo pipefail

APP_NAME="agent-panda"
BUNDLE_ID="com.msyu.AgentDock"
PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DESTINATION="${PROJECT_DIR}/${APP_NAME}.app"
SDK_PATH="${SDKROOT:-$(xcrun --show-sdk-path)}"
ARCH="$(uname -m)"

echo "Building ${APP_NAME} v2.5 (${ARCH}, release) with swiftc..."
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

swiftc \
    -O \
    -parse-as-library \
    -swift-version 5 \
    -target "${ARCH}-apple-macosx14.0" \
    -sdk "${SDK_PATH}" \
    -framework SwiftUI \
    -framework AppKit \
    -framework Foundation \
    -framework Carbon \
    -framework ApplicationServices \
    -framework UniformTypeIdentifiers \
    -o "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}" \
    "${SWIFT_FILES[@]}"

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
    <string>2.5.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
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
