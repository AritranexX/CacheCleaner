#!/usr/bin/env bash
# Builds the native app bundle. Needs only the Swift command line tools and the built-in
# macOS tools (codesign, iconutil), not Xcode itself.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ ! -f "Resources/Info.plist" ]; then
  echo "error: Resources/Info.plist is missing" >&2
  exit 1
fi
if [ ! -f "Resources/AppIcon.icns" ]; then
  echo "error: Resources/AppIcon.icns is missing" >&2
  exit 1
fi

swift build -c release --product CacheCleaner
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="$ROOT/dist/CacheCleaner.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/CacheCleaner" "$APP/Contents/MacOS/CacheCleaner"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/CacheCleaner"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signing lets macOS treat the bundle as one stable local app. It needs no Apple account.
codesign --force --sign - "$APP" >/dev/null

echo "Built $APP"
