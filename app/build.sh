#!/bin/zsh
# Builds the hq app and puts it in ~/Applications. Needs Apple's command line tools (xcode-select --install).
#   app/build.sh [FOLDER]        (another folder than ~/Applications, for trying something)
set -e
cd ${0:A:h}
app=${1:-$HOME/Applications}/hq.app
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT

# -target: without it the program asks for the newest macOS the compiler knows, and a click on the icon is refused
# on anything older ("error -10825"), while starting the program by hand still works.
swiftc -O -swift-version 5 -target $(uname -m)-apple-macos14.0 -o $tmp/hq Hq.swift
swiftc -O -swift-version 5 -o $tmp/icon Icon.swift
$tmp/icon $tmp/icon.png
mkdir $tmp/icon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s $tmp/icon.png --out $tmp/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s * 2)) $((s * 2)) $tmp/icon.png --out $tmp/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done

mkdir -p $app/Contents/MacOS $app/Contents/Resources
iconutil -c icns -o $app/Contents/Resources/icon.icns $tmp/icon.iconset
mv -f $tmp/hq $app/Contents/MacOS/hq
cp ../bin/hq-projects $app/Contents/Resources/hq-projects
cat > $app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.hq.place</string>
  <key>CFBundleName</key><string>hq</string>
  <key>CFBundleDisplayName</key><string>hq</string>
  <key>CFBundleExecutable</key><string>hq</string>
  <key>CFBundleIconFile</key><string>icon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Folder</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    <key>LSHandlerRank</key><string>None</string>
  </dict></array>
  <key>NSDesktopFolderUsageDescription</key><string>You picked a project that is on your Desktop.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>You picked a project that is in your Documents folder.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>You picked a project that is in your Downloads folder.</string>
</dict>
</plist>
PLIST
codesign --force --sign - $app 2>/dev/null
# Only the one in its usual place is made known to macOS, so a trial build never takes over the icon.
[[ -n $1 ]] || /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f $app
print "Built: $app"
