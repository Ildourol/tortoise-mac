#!/bin/sh
# Builds build/Tortoise.app (release, Apple Silicon arm64) from the SwiftPM target.
set -eu
cd "$(dirname "$0")/.."

version="$(tr -d '[:space:]' < VERSION)"
build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
app="build/Tortoise.app"

swift build -c release --arch arm64 --product TortoiseApp
bin="$(swift build -c release --arch arm64 --show-bin-path)/TortoiseApp"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Tortoise"
lipo "$app/Contents/MacOS/Tortoise" -verify_arch arm64

if ! output="$(strip -S "$app/Contents/MacOS/Tortoise" 2>&1)"; then
    echo "$output" >&2
    exit 1
fi

cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R assets/fonts "$app/Contents/Resources/Fonts"
cp -R assets/art "$app/Contents/Resources/Art"

cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Tortoise</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>org.tortoise.launcher</string>
    <key>CFBundleName</key>
    <string>Tortoise</string>
    <key>CFBundleDisplayName</key>
    <string>Tortoise</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>$build_number</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.role-playing-games</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Uses local cert from scripts/make-signing-cert.sh (or Developer ID via TORTOISE_SIGNING_IDENTITY)
# when present; falls back to ad-hoc signing for local development builds.
identity="${TORTOISE_SIGNING_IDENTITY:-Tortoise Local Signing}"
if security find-identity -p codesigning | grep -qF "\"$identity\""; then
    how="signed by $identity"
    set -- --timestamp=none --sign "$identity"
else
    how="ad-hoc signed (scripts/make-signing-cert.sh keeps macOS permissions across builds)"
    set -- --sign -
fi

if ! output="$(codesign --force "$@" "$app" 2>&1)"; then
    echo "$output" >&2
    exit 1
fi
echo "Built $app, $how"
