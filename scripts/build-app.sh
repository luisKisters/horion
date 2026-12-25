#!/bin/bash
# Builds build/Horion.app. Set SIGNING_IDENTITY for Developer ID signing.
# Usage: scripts/build-app.sh [--debug]   --debug: seconds instead of minutes after a small change; not for speed checks or releases.
set -euo pipefail
. "$(dirname "$0")/queue.sh"; queue_wait "$@"   # one job at a time on this Mac
cd "$(dirname "$0")/.."

# Google Calendar API (v4 Phase 8b): needs an iOS-type OAuth client ID, never committed. HORION_GOOGLE_CLIENT_ID comes from the
# environment or from .env in the main checkout (gitignored, and shared by its worktrees, so install.sh main finds it too).
if [ -z "${HORION_GOOGLE_CLIENT_ID:-}" ]; then
  MAIN_CHECKOUT="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  MAIN_CHECKOUT="${MAIN_CHECKOUT%/.git}"
  if [ -f "${MAIN_CHECKOUT:-$PWD}/.env" ]; then set -a; . "${MAIN_CHECKOUT:-$PWD}/.env"; set +a; fi
fi
if [ -z "${HORION_GOOGLE_CLIENT_ID:-}" ]; then echo "note: no HORION_GOOGLE_CLIENT_ID (environment or .env), this build has no Google sign-in" >&2; fi

CONFIG=release; [ "${1:-}" = "--debug" ] && CONFIG=debug
swift build -c "$CONFIG" --product Horion
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Horion"

APP=build/Horion.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Horion"
scripts/make-icon.sh   # no-op when design/icon/AppIcon.icns is newer than icon.svg
cp design/icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Geist (variable, SIL OFL 1.1) and its licence; Typeface.swift looks in Contents/Resources/Fonts first
mkdir -p "$APP/Contents/Resources/Fonts"
cp "Sources/Horion/Resources/Fonts/Geist[wght].ttf" Sources/Horion/Resources/Fonts/Geist-OFL.txt "$APP/Contents/Resources/Fonts/"

GOOGLE_PLIST=""
if [ -n "${HORION_GOOGLE_CLIENT_ID:-}" ]; then
  case "$HORION_GOOGLE_CLIENT_ID" in *.apps.googleusercontent.com) ;; *) echo "HORION_GOOGLE_CLIENT_ID must end in .apps.googleusercontent.com"; exit 1 ;; esac
  GOOGLE_SCHEME="com.googleusercontent.apps.${HORION_GOOGLE_CLIENT_ID%.apps.googleusercontent.com}"
  GOOGLE_PLIST="<key>HorionGoogleClientID</key><string>$HORION_GOOGLE_CLIENT_ID</string>
  <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>Google sign-in</string><key>CFBundleURLSchemes</key><array><string>$GOOGLE_SCHEME</string></array></dict></array>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Horion</string>
  <key>CFBundleDisplayName</key><string>Horion</string>
  <key>CFBundleIdentifier</key><string>com.luiskisters.horion</string>
  <key>CFBundleExecutable</key><string>Horion</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1.1</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>Horion shows and edits the events in your Google, iCloud and local calendars.</string>
  <key>NSCalendarsUsageDescription</key><string>Horion shows and edits the events in your Google, iCloud and local calendars.</string>
  $GOOGLE_PLIST
  <key>NSContactsUsageDescription</key><string>Horion shows the names of guests that events list only by their email address, and suggests people when you add participants.</string>
</dict>
</plist>
PLIST

if [ -n "${SIGNING_IDENTITY:-}" ]; then
  codesign --force --sign "$SIGNING_IDENTITY" --options runtime --timestamp --entitlements scripts/Horion.entitlements "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "Built $APP"
