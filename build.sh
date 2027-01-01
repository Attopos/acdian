#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"
APP="${ACDIAN_BUILD_DIR:-/private/tmp/acdian-build-$UID}/ACdian.app"
MODULE_CACHE="${ACDIAN_MODULE_CACHE:-/private/tmp/acdian-swift-cache-$UID}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$MODULE_CACHE"
xcrun swiftc -swift-version 5 -O -module-cache-path "$MODULE_CACHE" -target arm64-apple-macos14.0 -lsqlite3 -framework SwiftUI -framework AppKit -framework WebKit -framework PDFKit -framework UniformTypeIdentifiers -framework AVKit -framework QuickLookThumbnailing -framework Security -framework Metal -framework MetalKit -framework QuartzCore -framework Vision -framework EventKit -framework MapKit -framework AppIntents Sources/*.swift -o "$APP/Contents/MacOS/acdian"
cp -R Resources/. "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>acdian</string>
<key>CFBundleIdentifier</key><string>com.acdian.reader</string>
<key>CFBundleName</key><string>ACdian</string>
<key>CFBundleDisplayName</key><string>ACdian</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.11.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>es</string><string>zh-Hans</string></array>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSDesktopFolderUsageDescription</key><string>ACdian accesses your existing local pages and saves your edits.</string>
<key>NSDocumentsFolderUsageDescription</key><string>ACdian accesses your existing local pages and saves your edits.</string>
<key>NSCalendarsWriteOnlyAccessUsageDescription</key><string>ACdian writes captured events directly into Apple Calendar.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>ACdian adds captured events into Apple Calendar.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>com.acdian.reader</string><key>CFBundleURLSchemes</key><array><string>acdian</string></array></dict></array>
</dict></plist>
PLIST
if [[ -n "${ACDIAN_BUNDLE_ID:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ACDIAN_BUNDLE_ID" "$APP/Contents/Info.plist"
fi
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
"$APP/Contents/MacOS/acdian" --smoke-test
echo "Built: $APP"
python3 package.py "$APP" "${ACDIAN_OUTPUT_DIR:-$ROOT/dist}"
