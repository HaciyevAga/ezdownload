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

lame_url=https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz
lame_sha=9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
# Built from source, because LAME publishes no Mac program. It uses only libraries that are part of macOS.
if ! build/lame --version 2>/dev/null | grep -q "version 4.1 "; then
  src=$(mktemp -d)
  trap 'rm -rf "$src"' EXIT
  curl -fsSL --retry 3 -o "$src/lame.tar.gz" "$lame_url"
  echo "$lame_sha  $src/lame.tar.gz" | shasum -a 256 -c - >/dev/null || { echo "LAME download does not match its checksum" >&2; exit 1; }
  tar -xzf "$src/lame.tar.gz" -C "$src"
  (
    cd "$src/lame-4.1"
    export MACOSX_DEPLOYMENT_TARGET=15.4 PKG_CONFIG=/usr/bin/false ac_cv_prog_cc_c23=no
    export CFLAGS="-O2 -arch arm64 -Wno-implicit-function-declaration"
    { ./configure --disable-shared --disable-decoder --disable-nls --disable-dependency-tracking && make -j8; } >"$src/log" 2>&1
  ) || { tail -20 "$src/log" >&2; echo "LAME did not build" >&2; exit 1; }
  strip "$src/lame-4.1/frontend/lame"
  cp "$src/lame-4.1/frontend/lame" build/lame
fi

swift build -c release --arch arm64

app=build/EzDownload.app
rm -rf "$app" build/EzDownload.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp scripts/Info.plist "$app/Contents/Info.plist"
cp scripts/AppIcon.icns packaging/QuickJS-LICENSE.txt packaging/LAME-LICENSE.txt "$app/Contents/Resources/"
cp .build/arm64-apple-macosx/release/EzDownload "$app/Contents/MacOS/"
install -m 755 build/qjs build/lame "$app/Contents/Helpers/"

flags=(--force --sign "${SIGN_ID:--}")
[ -n "${SIGN_ID:-}" ] && flags+=(--options runtime --timestamp)
codesign "${flags[@]}" "$app/Contents/Helpers/qjs" "$app/Contents/Helpers/lame"
codesign "${flags[@]}" "$app"
codesign --verify --strict --deep "$app"

ditto -c -k --keepParent "$app" build/EzDownload.zip
du -sh "$app" | cut -f1
shasum -a 256 build/EzDownload.zip
