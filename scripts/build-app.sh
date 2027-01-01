#!/bin/bash
# Builds build/EzDownload.app and build/EzDownload.zip.
# SIGN_ID="Developer ID Application: ..." signs for release; without it the app is signed for local use only.
set -euo pipefail
cd "$(dirname "$0")/.."

qjs_url=https://github.com/quickjs-ng/quickjs/releases/download/v0.19.0/qjs-darwin-arm64
qjs_sha=7d5cb645b74e3c3f69b5b3b1c0467851d8d6e597c6edff12f60492a5af09e662
check_qjs() { echo "$qjs_sha  build/qjs" | shasum -a 256 -c - >/dev/null 2>&1; }

mkdir -p build
check_qjs || curl -fsSL --retry 3 -o build/qjs "$qjs_url"
check_qjs || { echo "QuickJS download does not match its checksum" >&2; exit 1; }
chmod +x build/qjs

swift build -c release --arch arm64

app=build/EzDownload.app
rm -rf "$app" build/EzDownload.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp scripts/Info.plist "$app/Contents/Info.plist"
cp scripts/AppIcon.icns packaging/QuickJS-LICENSE.txt "$app/Contents/Resources/"
cp .build/arm64-apple-macosx/release/EzDownload "$app/Contents/MacOS/"
install -m 755 build/qjs "$app/Contents/Helpers/qjs"

flags=(--force --sign "${SIGN_ID:--}")
[ -n "${SIGN_ID:-}" ] && flags+=(--options runtime --timestamp)
codesign "${flags[@]}" "$app/Contents/Helpers/qjs"
codesign "${flags[@]}" "$app"
codesign --verify --strict --deep "$app"

ditto -c -k --keepParent "$app" build/EzDownload.zip
du -sh "$app" | cut -f1
shasum -a 256 build/EzDownload.zip
