#!/bin/bash

# Exit immediately if any command fails
set -e

echo "=== Building AppLocker ==="

# 1. Clean previous build if exists
if [ -d "AppLocker.app" ]; then
    echo "Cleaning old AppLocker.app..."
    rm -rf AppLocker.app
fi

# 2. Create the App Bundle directories
echo "Creating folder structure..."
mkdir -p AppLocker.app/Contents/MacOS
mkdir -p AppLocker.app/Contents/Resources

# 3. Compile the Swift source files
echo "Compiling Swift files..."
swiftc -o AppLocker.app/Contents/MacOS/AppLocker \
    Sources/AppLocker/main.swift \
    Sources/AppLocker/AppLockerApp.swift \
    Sources/AppLocker/LockerService.swift \
    Sources/AppLocker/LockOverlayView.swift \
    Sources/AppLocker/SettingsView.swift \
    Sources/AppLocker/KeychainHelper.swift \
    -framework AppKit \
    -framework SwiftUI \
    -framework LocalAuthentication \
    -framework ServiceManagement

# 4. Create the Info.plist file
echo "Writing Info.plist..."
cat <<EOF > AppLocker.app/Contents/Info.plist
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>AppLocker</string>
    <key>CFBundleDisplayName</key>
    <string>AppLocker</string>
    <key>CFBundleIdentifier</key>
    <string>com.antigravity.AppLocker</string>
    <key>CFBundleExecutable</key>
    <string>AppLocker</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSFaceIDUsageDescription</key>
    <string>AppLocker requires Face ID or Touch ID authentication to unlock your locked applications.</string>
</dict>
</plist>
EOF

# 5. Set executable permissions
chmod +x AppLocker.app/Contents/MacOS/AppLocker

echo "=== Build Completed Successfully! ==="
echo "You can launch the app by running: open AppLocker.app"
