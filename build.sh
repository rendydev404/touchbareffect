#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=PetirBar.app
rm -rf $APP; mkdir -p $APP/Contents/MacOS
swiftc -O -target arm64-apple-macosx14.2 -swift-version 5 main.swift efek.swift shader.swift mesin.swift kucing.swift -o $APP/Contents/MacOS/PetirBar -framework AppKit -framework ServiceManagement
cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.petirbar.app</string>
<key>CFBundleName</key><string>PetirBar</string>
<key>CFBundleExecutable</key><string>PetirBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>PetirBar membaca suara yang sedang diputar supaya efek Musik bergerak mengikuti lagu. Tidak ada yang direkam atau disimpan.</string>
<key>LSMinimumSystemVersion</key><string>14.2</string>
</dict></plist>
PL
codesign --force --deep -s - $APP
echo "Built $APP"
