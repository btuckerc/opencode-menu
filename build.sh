#!/bin/bash

set -e

echo "OpenCode Monitor Builder"
echo "========================"
echo ""

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

# Create build directory
mkdir -p build

echo "Building Swift app..."
swiftc -O -o build/OpenCodeMonitor \
	OpenCodeMonitor/main.swift \
	-framework Cocoa \
	-framework ServiceManagement

echo "Creating app bundle..."
APP_BUNDLE="build/OpenCode Monitor.app"
rm -rf "$APP_BUNDLE"

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp build/OpenCodeMonitor "$APP_BUNDLE/Contents/MacOS/"
cp OpenCodeMonitor/Info.plist "$APP_BUNDLE/Contents/"
chmod +x "$APP_BUNDLE/Contents/MacOS/OpenCodeMonitor"

echo ""
echo "Build complete: $APP_BUNDLE"
echo ""
echo "To install system-wide, run: ./install.sh"
