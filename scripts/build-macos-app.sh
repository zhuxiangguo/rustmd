#!/bin/sh
set -eu

root=$(CDPATH='' cd "$(dirname "$0")/.." && pwd)
cd "$root"
cargo build --locked --release -p rustmd-macos

app="$root/target/macos/RustMD.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$root/target/release/rustmd-macos" "$app/Contents/MacOS/RustMD"
install -m 644 "$root/crates/rustmd-macos/assets/RustMD.icns" "$app/Contents/Resources/RustMD.icns"
install -m 644 "$root/crates/rustmd-macos/vendor/mermaid.LICENSE" "$app/Contents/Resources/Mermaid-LICENSE.txt"
install -m 644 "$root/crates/rustmd-macos/vendor/mermaid.NOTICES" "$app/Contents/Resources/Mermaid-NOTICES.txt"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>RustMD</string>
    <key>CFBundleIdentifier</key><string>com.github.zhuxiangguo.rustmd</string>
    <key>CFBundleName</key><string>RustMD</string>
    <key>CFBundleIconFile</key><string>RustMD.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
printf '%s\n' "$app"
