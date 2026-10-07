#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
# First build the app. Optional args: derived-data path, configuration, --ui.
derived_data="${1:-.build/xcode}"
configuration="${2:-Debug}"
products="$derived_data/Build/Products/$configuration"
bundle="$PWD/.build/Grab It UI Checks.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" .build/app-test-module-cache
if [[ -f "$products/Grab It.app/Contents/Resources/Assets.car" ]]; then
  ditto "$products/Grab It.app/Contents/Resources/Assets.car" "$bundle/Contents/Resources/Assets.car"
fi
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>us.flymedia.GrabIt.UIChecks</string>
<key>CFBundleExecutable</key><string>UIRegression</string>
<key>CFBundleName</key><string>Grab It UI Checks</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
xcrun swiftc -parse-as-library -swift-version 6 -target "$(uname -m)-apple-macos15.0" \
  -sdk "$(xcrun --sdk macosx --show-sdk-path)" -module-cache-path .build/app-test-module-cache \
  -I "$products" -Xcc "-fmodule-map-file=$derived_data/Build/Intermediates.noindex/GeneratedModuleMaps/ProcessBridge.modulemap" \
  App/AppModel.swift App/Views/*.swift Tests/AppUIRegression.swift \
  "$products/DownloaderCore.o" "$products/ProcessBridge.o" \
  -o "$bundle/Contents/MacOS/UIRegression"
"$bundle/Contents/MacOS/UIRegression" "${3:-}"
