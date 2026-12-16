#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "Build on macOS with Xcode Command Line Tools." >&2; exit 1; }
arch="$(uname -m)"
app="dist/TwinDesk.app"
res="$app/Contents/Resources"
sdk="@microsoft/copilot-sdk-darwin-$(node -p 'process.arch')"
[[ -d "node_modules/$sdk" ]] || { echo "Run npm ci with optional dependencies enabled." >&2; exit 1; }
node="$(node -p 'process.execPath')"
license="$(dirname "$node")/../LICENSE"
if [[ ! -f "$license" ]]; then
  license="${NODE_LICENSE:-}"
  [[ -f "$license" ]] || { echo "Set NODE_LICENSE to the LICENSE supplied with your Node distribution." >&2; exit 1; }
fi
mkdir -p "$app/Contents/MacOS" "$res"
xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos14.0" macos/*.swift -o "$app/Contents/MacOS/TwinDesk"
cp macos/Info.plist "$app/Contents/"
icons="$(mktemp -d)"
trap 'rm -rf "$icons"' EXIT
xcrun swift scripts/icon.swift "$icons/AppIcon.iconset"
iconutil -c icns "$icons/AppIcon.iconset" -o "$res/AppIcon.icns"
cp "$node" "$res/node"
cp "$license" "$res/Node-LICENSE.txt"
cp macos/Copilot-SDK-LICENSE.txt "$res/"
ditto bridge "$res/bridge"
ditto node_modules "$res/node_modules"
/usr/bin/codesign --force --sign - "$app"
/usr/bin/codesign --verify --deep --strict "$app"
echo "Built $app ($arch)"
