#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
cd -- "$project_dir"
output_dir="$project_dir/.build"
app_name="Keycap Caper.app"
publisher_signer="$HOME/Library/Application Support/Keycap Caper Release Publisher/sign-app"
signer="${CAPER_APP_SIGNER:-}"
if [[ -z "$signer" && -e "$publisher_signer" ]]; then
    signer="$publisher_signer"
fi
if [[ -n "$signer" && ( "$signer" != /* || ! -f "$signer" || ! -x "$signer" ) ]]; then
    echo "The code signing tool must be an executable file at an absolute path." >&2
    exit 1
fi
mkdir -p -- "$output_dir"
staging_dir="$(mktemp -d "$output_dir/staging.XXXXXXXX")"
trap 'rm -rf -- "$staging_dir"' EXIT
app="$staging_dir/$app_name"
mkdir -p -- "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"

cp -X -- "$project_dir/Info.plist" "$app/Contents/Info.plist"
for artwork in Kitten Rascal Pickles Pipkin Periscope Bandit Paprika Pebble \
    DeskEsc DeskSlipper DeskBobber DeskTile RaccoonGrip OtterGrip RascalGrip \
    RascalAnatomy RascalAnatomyWalk RascalBox StashPouch YarnBall; do
    cp -X -- "$project_dir/Art/$artwork.png" "$app/Contents/Resources/"
done
mkdir -p -- "$app/Contents/Resources/Plush"
cp -X -- "$project_dir"/Art/Plush/*.webp "$app/Contents/Resources/Plush/"

cp -X -- "$project_dir/Branding/UpdatePublicKey.txt" "$app/Contents/Resources/"
iconset="$staging_dir/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$project_dir/Branding/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" "$project_dir/Branding/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
mkdir -p -- "$app/Contents/Resources/Sounds"
cp -X -- "$project_dir"/Sounds/*.wav "$app/Contents/Resources/Sounds/"
cp -X -- "$project_dir"/ThirdParty/*.txt "$app/Contents/Resources/"

flags=(-O -file-prefix-map "$project_dir=." -debug-prefix-map "$project_dir=." -file-compilation-dir .)
for arch in arm64 x86_64; do
    target="$arch-apple-macosx13.0"
    xcrun swiftc "${flags[@]}" -target "$target" -module-name CaperUpdateInstaller \
        Tools/UpdateInstaller.swift -o "$staging_dir/helper-$arch"
    xcrun clang -target "$target" -O2 -DNDEBUG -c Sources/Vorbis.c -o "$staging_dir/vorbis-$arch.o"
    xcrun swiftc "${flags[@]}" -target "$target" -import-objc-header Sources/Vorbis.h \
        "$staging_dir/vorbis-$arch.o" -module-name GreenEyedCat \
        Sources/*.swift -o "$staging_dir/pet-$arch"
done
xcrun lipo -create "$staging_dir"/helper-{arm64,x86_64} -output "$app/Contents/Helpers/CaperUpdateInstaller"
xcrun lipo -create "$staging_dir"/pet-{arm64,x86_64} -output "$app/Contents/MacOS/GreenEyedCat"
if [[ -n "$signer" ]]; then
    "$signer" "$app/Contents/Helpers/CaperUpdateInstaller"
    "$signer" "$app"
else
    codesign --force --sign - "$app/Contents/Helpers/CaperUpdateInstaller"
    codesign --sign - "$app"
fi
codesign --verify --deep --strict "$app"

xcrun swift - "$app" "$output_dir/$app_name" <<'SWIFT'
import Darwin
let source = CommandLine.arguments[1], destination = CommandLine.arguments[2]
if renamex_np(source, destination, UInt32(RENAME_EXCL)) != 0 {
    guard errno == EEXIST, renamex_np(source, destination, UInt32(RENAME_SWAP)) == 0 else {
        perror("publish app")
        exit(1)
    }
}
SWIFT
printf '%s\n' "$output_dir/$app_name"
