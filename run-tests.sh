#!/bin/bash
# Compiles the app's logic and UI into CLI test binaries and runs them.
# Nothing here touches the real Motorcycle volume -- it works in /tmp.
set -euo pipefail

cd "$(dirname "$0")"

TMP=$(mktemp -d)

echo "###  logic tests  ###"
swiftc \
	-framework AppKit -framework NetFS \
	-o "$TMP/logic-tests" \
	Sources/Config.swift \
	Sources/FileNaming.swift \
	Sources/VolumeMounter.swift \
	Sources/Importer.swift \
	Tests/main.swift
"$TMP/logic-tests"

echo ""
echo "###  UI smoke tests  ###"
swiftc \
	-framework AppKit -framework NetFS \
	-o "$TMP/ui-tests" \
	Sources/Config.swift \
	Sources/FileNaming.swift \
	Sources/VolumeMounter.swift \
	Sources/Importer.swift \
	Sources/SettingsWindow.swift \
	Sources/MainWindow.swift \
	Tests/UISmoke/main.swift
"$TMP/ui-tests"
