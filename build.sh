#!/bin/sh
# Builds "Divoom Control.app" and installs it into ~/Applications.
set -e
cd "$(dirname "$0")"
SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk 2>/dev/null | sort | tail -1)
SDK=${SDK:-$(xcrun --show-sdk-path)}
APP="build/Divoom Control.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources" && cp examples/claude-says-hi.json "$APP/Contents/Resources/"
swiftc -O -target arm64-apple-macos26.0 -sdk "$SDK" Sources/*.swift -o "$APP/Contents/MacOS/DivoomControl"
codesign -s - -f "$APP"
mkdir -p ~/Applications && rm -rf ~/Applications/"Divoom Control.app" && cp -R "$APP" ~/Applications/
echo "Installed ~/Applications/Divoom Control.app"
