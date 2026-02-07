#!/bin/bash

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "OpenCode Monitor Builder"
echo "========================"
echo ""

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

# --- Toolchain checks ---

# Prefer xcrun swiftc (resolves through xcode-select, avoids toolchain conflicts)
if xcrun --find swiftc &>/dev/null; then
	SWIFTC="xcrun swiftc"
elif command -v swiftc &>/dev/null; then
	SWIFTC="swiftc"
else
	echo -e "${RED}Error: Swift compiler not found${NC}"
	echo "Install Xcode Command Line Tools: xcode-select --install"
	exit 1
fi

SWIFT_VERSION=$($SWIFTC --version 2>&1 | head -1)
echo -e "${GREEN}✓${NC} $SWIFT_VERSION"

# Check for the known SwiftBridging module conflict (duplicate modulemap definitions)
SWIFT_INCLUDE="/Library/Developer/CommandLineTools/usr/include/swift"
if [ -f "$SWIFT_INCLUDE/module.modulemap" ] && [ -f "$SWIFT_INCLUDE/bridging.modulemap" ]; then
	if grep -q 'module SwiftBridging' "$SWIFT_INCLUDE/module.modulemap" 2>/dev/null &&
		grep -q 'module SwiftBridging' "$SWIFT_INCLUDE/bridging.modulemap" 2>/dev/null; then
		echo -e "${RED}Error: Conflicting Swift module definitions detected${NC}"
		echo ""
		echo "  The file $SWIFT_INCLUDE/module.modulemap"
		echo "  conflicts with bridging.modulemap (both define 'SwiftBridging')."
		echo ""
		echo "  Fix by reinstalling Xcode Command Line Tools:"
		echo "    sudo rm -rf /Library/Developer/CommandLineTools"
		echo "    xcode-select --install"
		echo ""
		echo "  Or if you have Xcode.app installed, switch to it:"
		echo "    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
		exit 1
	fi
fi

# Check macOS SDK is available
if ! xcrun --show-sdk-path &>/dev/null 2>&1; then
	echo -e "${RED}Error: macOS SDK not found${NC}"
	echo "Install Xcode Command Line Tools: xcode-select --install"
	exit 1
fi

# --- Build ---

mkdir -p build

echo "Building Swift app..."
BUILD_LOG="build/build.log"

if $SWIFTC -O -o build/OpenCodeMonitor \
	OpenCodeMonitor/main.swift \
	-framework Cocoa \
	-framework ServiceManagement 2>"$BUILD_LOG"; then
	echo -e "${GREEN}✓${NC} Build successful"
	rm -f "$BUILD_LOG"
else
	echo -e "${RED}Error: Build failed${NC}"
	echo ""
	# Show a concise summary: just the actual error lines, not the full module trace
	grep -E '^.*error:' "$BUILD_LOG" | head -5
	echo ""
	echo "Full build log: $BUILD_LOG"
	exit 1
fi

echo "Creating app bundle..."
APP_BUNDLE="build/OpenCode Monitor.app"
rm -rf "$APP_BUNDLE"

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp build/OpenCodeMonitor "$APP_BUNDLE/Contents/MacOS/"
cp OpenCodeMonitor/Info.plist "$APP_BUNDLE/Contents/"
chmod +x "$APP_BUNDLE/Contents/MacOS/OpenCodeMonitor"

echo ""
echo -e "${GREEN}Build complete:${NC} $APP_BUNDLE"
echo ""
echo "To install system-wide, run: ./install.sh"
