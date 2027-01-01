#!/bin/bash
# Builds build/EzDownload.app and build/EzDownload.zip.
# SIGN_ID="Developer ID Application: ..." signs for release; without it the app is signed for local use only.
set -euo pipefail
cd "$(dirname "$0")/.."

min=$(plutil -extract LSMinimumSystemVersion raw scripts/Info.plist)
needs_only_min() { vtool -show-build "$1" 2>/dev/null | grep -q "minos $min\$"; }

mkdir -p build
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT
fetch() {  # name, URL, SHA-256
  curl -fsSL --retry 3 -o "$src/$1.tar.gz" "$2"
  echo "$3  $src/$1.tar.gz" | shasum -a 256 -c - >/dev/null || { echo "The $1 download does not match its checksum" >&2; exit 1; }
  tar -xzf "$src/$1.tar.gz" -C "$src"
}

# Both helpers are built from source: QuickJS's own Mac program is made for macOS 26, and LAME publishes none.
if [ "$(build/qjs --version 2>/dev/null)" != 0.19.0 ] || ! needs_only_min build/qjs; then
  fetch QuickJS https://github.com/quickjs-ng/quickjs/archive/refs/tags/v0.19.0.tar.gz \
    99e20b45dc75293abad3a795957de1a5302e16bdbc707c93550aaf20c9891baf
  (
    cd "$src/quickjs-0.19.0"
    cc -O3 -DNDEBUG -arch arm64 "-mmacosx-version-min=$min" -funsigned-char -w -D_GNU_SOURCE -DQUICKJS_NG_BUILD -o qjs \
      qjs.c gen/repl.c gen/standalone.c quickjs.c quickjs-libc.c libregexp.c libunicode.c dtoa.c
    strip qjs
  )
  cp "$src/quickjs-0.19.0/qjs" build/qjs
fi

# LAME uses only libraries that are part of macOS.
if ! build/lame --version 2>/dev/null | grep -q "version 4.1 " || ! needs_only_min build/lame; then
  fetch LAME https://downloads.sourceforge.net/project/lame/lame/4.1/lame-4.1.tar.gz \
    9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
  (
    cd "$src/lame-4.1"
    export MACOSX_DEPLOYMENT_TARGET=$min PKG_CONFIG=/usr/bin/false ac_cv_prog_cc_c23=no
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
for program in "$app"/Contents/{MacOS,Helpers}/*; do
  needs_only_min "$program" || { echo "$program is not built for macOS $min" >&2; exit 1; }
done

flags=(--force --sign "${SIGN_ID:--}")
[ -n "${SIGN_ID:-}" ] && flags+=(--options runtime --timestamp)
codesign "${flags[@]}" "$app/Contents/Helpers/qjs" "$app/Contents/Helpers/lame"
codesign "${flags[@]}" "$app"
codesign --verify --strict --deep "$app"

ditto -c -k --keepParent "$app" build/EzDownload.zip
du -sh "$app" | cut -f1
shasum -a 256 build/EzDownload.zip
