#!/bin/bash
set -euo pipefail

on_error() {
  echo ""
  echo "ClickFlow installation failed. See the error above."
  echo "Your previous installed ClickFlow app has not been overwritten if compilation failed."
  if [ -t 0 ]; then read -r -p 'Press Return to close...' || true; fi
}
trap on_error ERR

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_PARENT="$HOME/Applications"
APP_DIR="$APP_PARENT/ClickFlow.app"
STAGED_APP="$APP_PARENT/.ClickFlow-stage-$$.app"
BACKUP_APP="$APP_PARENT/.ClickFlow-backup-$$.app"
CONTENTS="$STAGED_APP/Contents"
BINARY="$CONTENTS/MacOS/ClickFlow"
INSTALLED=0

cleanup() {
  # If a swap failed after moving the old app aside, put it back.
  if [ -d "$BACKUP_APP" ] && [ ! -e "$APP_DIR" ]; then
    mv "$BACKUP_APP" "$APP_DIR" || true
  fi
  if [ -d "$STAGED_APP" ]; then rm -rf "$STAGED_APP"; fi
  if [ "$INSTALLED" -eq 1 ] && [ -d "$BACKUP_APP" ]; then
    rm -rf "$BACKUP_APP"
  fi
}
trap cleanup EXIT

printf '\n====================================\n'
printf '   ClickFlow v1.0.1 — macOS installer\n'
printf '====================================\n\n'

if ! command -v xcrun >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1; then
  echo 'Apple Command Line Tools are required. Run: xcode-select --install'
  if [ -t 0 ]; then read -r -p 'Press Return to close...' || true; fi
  exit 1
fi

mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"

if command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  ICONSET="$CONTENTS/Resources/ClickFlow.iconset"
  mkdir -p "$ICONSET"
  for BASE in 16 32 128 256 512; do
    sips -s format png -z "$BASE" "$BASE" "$ROOT/Assets/ClickFlow.png" \
      --out "$ICONSET/icon_${BASE}x${BASE}.png" >/dev/null
    DOUBLE=$(( BASE * 2 ))
    sips -s format png -z "$DOUBLE" "$DOUBLE" "$ROOT/Assets/ClickFlow.png" \
      --out "$ICONSET/icon_${BASE}x${BASE}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/ClickFlow.icns"
  rm -rf "$ICONSET"
fi

printf '[1/3] Compiling native Swift app...\n'
xcrun swiftc \
  -swift-version 5 \
  -parse-as-library \
  -O \
  "$ROOT/Sources/ClickFlow.swift" \
  -o "$BINARY" \
  -framework AppKit \
  -framework SwiftUI \
  -framework ApplicationServices \
  -framework Carbon
chmod +x "$BINARY"

printf '[2/3] Signing app for local use...\n'
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - --timestamp=none "$STAGED_APP"
fi

printf '[3/3] Installing and launching ClickFlow...\n'
if [ -e "$APP_DIR" ]; then
  echo 'Updating the existing app. Your saved preferences will remain.'
  killall ClickFlow >/dev/null 2>&1 || true
  sleep 1
  mv "$APP_DIR" "$BACKUP_APP"
fi
mv "$STAGED_APP" "$APP_DIR"
INSTALLED=1
open "$APP_DIR"

printf '\nInstalled: %s\n' "$APP_DIR"
printf 'On first launch, allow ClickFlow in System Settings → Privacy & Security → Accessibility.\n'
printf 'If updating, macOS might require toggling Accessibility permission back on.\n\n'
if [ -t 0 ]; then read -r -p 'Press Return to close this window...' || true; fi
