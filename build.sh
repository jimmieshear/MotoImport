#!/bin/bash
# Builds MotoImport.app. Only needs the Command Line Tools -- no Xcode required.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="MotoImport"
OUT_DIR="${1:-..}"                 # default: the RenameMove folder alongside this project
APP="$OUT_DIR/$APP_NAME.app"

echo "==> Building $APP_NAME"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc \
	-O -whole-module-optimization \
	-target "arm64-apple-macosx12.0" \
	-framework AppKit -framework NetFS \
	-o "$APP/Contents/MacOS/$APP_NAME" \
	Sources/Config.swift \
	Sources/FileNaming.swift \
	Sources/VolumeMounter.swift \
	Sources/Importer.swift \
	Sources/SettingsWindow.swift \
	Sources/MainWindow.swift \
	Sources/AppDelegate.swift \
	Sources/main.swift

cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Optional icon: put an AppIcon.icns in ./Resources/ and it gets picked up.
if [ -f Resources/AppIcon.icns ]; then
	cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
	echo "==> Using Resources/AppIcon.icns"
fi

# Ad-hoc signature. Gives the app a stable identity so macOS remembers the
# disk-access permissions you grant it instead of asking every launch.
codesign --force --deep --sign - "$APP"

# Nudge Launch Services so the Finder picks up the droplet document types.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
	-f "$APP" 2>/dev/null || true

echo "==> Built $APP"
