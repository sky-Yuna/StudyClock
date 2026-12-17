#!/bin/zsh
set -eu
cd "${0:A:h}"
bundle="$HOME/Applications/桌面学习计时.app"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/桌面学习计时.app"
mkdir -p "$app/Contents/MacOS"
xcrun swiftc -O -swift-version 5 -parse-as-library ./*.swift -o "$app/Contents/MacOS/StudyClock"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.yueyuan.studytime</string>
<key>CFBundleName</key><string>桌面学习计时</string>
<key>CFBundleDisplayName</key><string>桌面学习计时</string>
<key>CFBundleExecutable</key><string>StudyClock</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -e "$bundle" ]]; then
    [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$bundle/Contents/Info.plist") == local.yueyuan.studytime ]]
fi
mkdir -p "$HOME/Applications"
ditto "$app" "$bundle"
codesign --verify --strict "$bundle"
