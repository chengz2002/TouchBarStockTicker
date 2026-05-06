#!/usr/bin/env bash
set -euo pipefail

APP_NAME="TouchBarStockTicker"
BUILD_DIR="build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"
mkdir -p "$BUILD_DIR/ModuleCache"

xcrun clang -c Sources/TouchBarStockTicker/PrivateTouchBarBridge.m \
  -o "$BUILD_DIR/PrivateTouchBarBridge.o" \
  -fobjc-arc \
  -isysroot "$(xcrun --show-sdk-path)" \
  -mmacosx-version-min=13.0 \
  -I Sources/TouchBarStockTicker

swiftc Sources/TouchBarStockTicker/main.swift \
  "$BUILD_DIR/PrivateTouchBarBridge.o" \
  -o "$MACOS/$APP_NAME" \
  -target "$(uname -m)-apple-macosx13.0" \
  -module-cache-path "$BUILD_DIR/ModuleCache" \
  -import-objc-header Sources/TouchBarStockTicker/TouchBarStockTicker-Bridging-Header.h \
  -framework AppKit

cp config.json "$RESOURCES/config.json"
cp Info.plist "$CONTENTS/Info.plist"

echo "Built $APP_DIR"
