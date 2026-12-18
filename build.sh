#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
project=$PWD
export COPYFILE_DISABLE=1
mkdir -p .build/headers dist
sdk="$project/.build/iPhoneOS15.6.sdk"
mac=$(xcrun --sdk macosx --show-sdk-path)
rev=0222fd5413cf4b9af096f37b4621afa2688572f7
(
    cd .build
    while read -r hash path; do
        if [ ! -f "$path" ]; then
            mkdir -p "$(dirname "$path")"
            curl -fsSL "https://raw.githubusercontent.com/theos/sdks/$rev/$path" -o "$path.tmp"
            printf '%s  %s\n' "$hash" "$path.tmp" | shasum -a 256 -c -
            mv "$path.tmp" "$path"
        fi
    done < ../package/sdk.sha256
    shasum -a 256 -c --quiet ../package/sdk.sha256
    ln -sfn "$sdk/System/Library/Frameworks/OpenGLES.framework" headers/
)
work=$(mktemp -d "$project/.build/compile.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/data/var/jb/Applications/LiveViewUSB.app"
mkdir -p "$work/lib" "$work/control" "$app"
usb="$project/vendor/libusb"
uvc="$project/vendor/libuvc"
# Apple's command-line tools include UIKit and Darwin USB headers. Link only iOS stubs.
flags=(-target arm64-apple-ios15.0 -Os -isysroot "$mac" -Wno-incompatible-sysroot
       -iframework "$project/.build/headers" -iframework "$mac/System/iOSSupport/System/Library/Frameworks"
       -isystem "$mac/System/iOSSupport/usr/include" -I"$usb/Xcode" -I"$usb/libusb" -I"$uvc/include")
(
    cd "$work/lib"
    clang "${flags[@]}" -c "$usb"/libusb/*.c "$usb"/libusb/os/*.c "$uvc"/src/*.c
    cd "$work"
    clang "${flags[@]}" -fobjc-arc -Wall -Wextra -Werror -c "$project"/app/*.m
    clang -target arm64-apple-ios15.0 -isysroot "$sdk" -fobjc-arc -Wl,-platform_version,ios,15.0,15.6 \
        -Wl,-dead_strip,-x,-fatal_warnings *.o lib/*.o -framework UIKit -framework CoreGraphics \
        -framework AVFoundation -framework CoreVideo -framework CoreMedia -framework CoreText \
        -framework ImageIO -framework Foundation -framework CoreFoundation -framework IOKit -o "$app/LiveViewUSB"
)
cp app/Info.plist app/*Icon60@*.png "$app/"
cat vendor/libusb/AUTHORS vendor/libusb/COPYING vendor/libuvc/LICENSE.txt > "$app/Licenses.txt"
cp package/{control,postinst,prerm} "$work/control/"
chmod 755 "$work"/control/{postinst,prerm} "$app/LiveViewUSB"
codesign --force --sign - --timestamp=none --generate-entitlement-der --entitlements app/USB.entitlements "$app"
codesign --verify --strict "$app"
(
    cd "$work"
    printf '2.0\n' > debian-binary
    opts=(--no-mac-metadata --format=ustar --uid 0 --gid 0 --uname root --gname wheel)
    bsdtar "${opts[@]}" -czf control.tar.gz -C control ./control ./postinst ./prerm
    bsdtar "${opts[@]}" -czf data.tar.gz -C data ./var/jb/Applications/LiveViewUSB.app
    bsdtar --format=arbsd --uid 0 --gid 0 -cf app.deb debian-binary control.tar.gz data.tar.gz
)
deb="dist/AViOS_$(awk '/^Version:/{print $2}' package/control)_iphoneos-arm64.deb"
mv "$work/app.deb" "$deb"
shasum -a 256 "$deb"
