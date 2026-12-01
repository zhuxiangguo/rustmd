#!/bin/sh
set -eu

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
cd "$root"

version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
arch=$(uname -m)
app="$root/target/macos/RustMD.app"
dist="$root/dist"
name="RustMD-$version-macos-$arch"
dmg="$dist/$name.dmg"
zip="$dist/$name.zip"

# 没有现成产物时才重新编译。
if [ ! -x "$app/Contents/MacOS/RustMD" ]; then
    if ! command -v cargo >/dev/null 2>&1; then
        echo "error: 缺少 $app，且当前环境没有 cargo。请先运行 ./scripts/build-macos-app.sh" >&2
        exit 1
    fi
    ./scripts/build-macos-app.sh
fi

# 使用 ad-hoc 签名，否则 Apple Silicon 上会拒绝启动。
codesign --force --deep --sign - "$app" >/dev/null 2>&1 ||
    { echo "error: ad-hoc 签名失败" >&2; exit 1; }

rm -rf "$root/target/macos/dmg"
mkdir -p "$root/target/macos/dmg" "$dist"
cp -R "$app" "$root/target/macos/dmg/RustMD.app"
ln -s /Applications "$root/target/macos/dmg/Applications"

# xattr -c 避免把开发机的扩展属性带进发布包。
xattr -cr "$root/target/macos/dmg/RustMD.app"

rm -f "$dmg" "$zip"
hdiutil create -quiet -volname "RustMD $version" \
    -srcfolder "$root/target/macos/dmg" -fs HFS+ \
    -format UDZO -ov "$dmg"

ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

(cd "$dist" && shasum -a 256 "$(basename "$dmg")" "$(basename "$zip")" > "$name.sha256")

printf '%s\n%s\n%s\n' "$dmg" "$zip" "$dist/$name.sha256"
