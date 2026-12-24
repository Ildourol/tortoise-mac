#!/bin/sh
# Builds build/Tortoise.app and packs dist/Tortoise-<version>-macOS-arm64.zip (+ .sha256).
# Pass --dmg to also create dist/Tortoise-<version>-macOS-arm64.dmg (+ .sha256).
# NEVER bundles any game client files.
set -eu
cd "$(dirname "$0")/.."

make_dmg=0
if [ "${1:-}" = "--dmg" ]; then
    make_dmg=1
fi

version="$(tr -d '[:space:]' < VERSION)"
name="Tortoise-$version-macOS-arm64"
app="build/Tortoise.app"

scripts/build-app.sh
codesign --verify --strict "$app"

# Refuse packaging if any proprietary game files ever ended up inside the app bundle.
forbidden="$(find "$app" -iname '*.mpq' -o -iname 'wow.exe' -o -iname 'realmlist.wtf' || true)"
if [ -n "$forbidden" ]; then
    echo "Refusing to pack: forbidden game files found inside $app:" >&2
    echo "$forbidden" >&2
    exit 1
fi

# Reproducibility / path-leak guard: refuse to pack if build or home paths leaked into the bundle.
leaks="$(LC_ALL=C grep -r -a -l -F -e "$PWD" -e "${HOME:-/nonexistent}" "$app" || true)"
if [ -n "$leaks" ]; then
    echo "Not packed: absolute build/home path leaked into:" >&2
    echo "$leaks" >&2
    exit 1
fi

mkdir -p dist
rm -f "dist/$name.zip" "dist/$name.zip.sha256"
TZ=UTC ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "dist/$name.zip"
(cd dist && shasum -a 256 "$name.zip" > "$name.zip.sha256")
echo "Packed dist/$name.zip"
cat "dist/$name.zip.sha256"

if [ "$make_dmg" -eq 1 ]; then
    rm -f "dist/$name.dmg" "dist/$name.dmg.sha256"
    dmg_stage="$(mktemp -d)"
    trap 'rm -rf "$dmg_stage"' EXIT INT TERM
    ditto "$app" "$dmg_stage/Tortoise.app"
    ln -s /Applications "$dmg_stage/Applications"
    hdiutil create -volname "Tortoise $version" -srcfolder "$dmg_stage" -ov -format UDZO "dist/$name.dmg"
    hdiutil verify "dist/$name.dmg"
    (cd dist && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
    echo "Packed dist/$name.dmg"
    cat "dist/$name.dmg.sha256"
fi
