#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$#" -gt 1 ]]; then echo "用法见 README.md" >&2; exit 2; fi
case "${1:-}" in
    --source-only) exec /usr/bin/python3 -B BuildTools/public_source.py pack ;;
    --verify-source) exec /usr/bin/python3 -B BuildTools/public_source.py verify ;;
    --verify-dmg) exec /usr/bin/python3 -IB BuildTools/disk_image.py verify ;;
    ""|--install|--local-only|--dmg) ;;
    *) echo "用法见 README.md" >&2; exit 2 ;;
esac
stage="$(mktemp -d "${TMPDIR:-/tmp}/LongTaskGuard.XXXXXXXX")"
trap '[[ "$stage" = */LongTaskGuard.???????? ]] && rm -r -- "$stage"' EXIT
# Build the app from the reviewed snapshot and its own Info.plist.
source_root="$PWD"
if [[ "${1:-}" != "--local-only" ]]; then
    source_root="$stage/source"
    /usr/bin/python3 -B BuildTools/public_source.py prepare "$source_root"
fi
app="$stage/长任务守护.app"
icons="$stage/TaskGuard.iconset"
mkdir -p .build "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
plist="$app/Contents/Info.plist"
cp "$source_root/BuildTools/Info.plist" "$plist"
cp "$source_root/LICENSE" "$app/Contents/Resources/LICENSE"
plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 "$source_root/BuildTools/AppIcon.swift" -o "$stage/draw-icon"
"$stage/draw-icon" "$icons"
iconutil --convert icns --output "$app/Contents/Resources/TaskGuard.icns" "$icons"
binary="$app/Contents/MacOS/LongTaskGuard"
compile_app() {
    xcrun swiftc -parse-as-library -swift-version 5 -O -module-name LongTaskGuard \
        -target "$1-apple-macos14.0" "$source_root"/Sources/*.swift -o "$2"
}
sign_options=(--force --sign - --identifier "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")")
if [[ "${1:-}" == "--dmg" ]]; then
    for arch in arm64 x86_64; do
        compile_app "$arch" "$stage/LongTaskGuard-$arch"
    done
    xcrun lipo -create "$stage/LongTaskGuard-arm64" "$stage/LongTaskGuard-x86_64" -output "$binary"
    sign_options+=(--options runtime)
else
    compile_app "$(uname -m)" "$binary"
fi
codesign "${sign_options[@]}" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
archive="$PWD/.build/长任务守护.zip"
ditto -c -k --norsrc --keepParent "$app" "$stage/app.zip"
if [[ "$source_root" == "$stage/source" ]]; then
    /usr/bin/python3 -B BuildTools/public_source.py finish "$source_root"
else
    echo "仅构建本机应用。公开源码包未更新。" >&2
fi
if [[ "${1:-}" == "--dmg" ]]; then
    /usr/bin/python3 -IB "$source_root/BuildTools/disk_image.py" create "$app"
fi
mv -f "$stage/app.zip" "$archive"
echo "$archive"
if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    target="$HOME/Applications/长任务守护.app"
    if [[ -e "$target" ]]; then
        echo "已存在同名应用。请先退出并移走旧版，避免覆盖正在运行的程序。" >&2
        exit 2
    fi
    ditto --norsrc "$app" "$target"
    codesign --verify --deep --strict "$target"
    echo "$target"
fi
