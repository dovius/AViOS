#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
flags=(-fobjc-arc -Wall -Werror -Ivendor/libuvc/include -Ivendor/libusb/libusb -Iapp
       -framework CoreMedia -framework Foundation -framework CoreGraphics -framework ImageIO -Wl,-dead_strip)
clang "${flags[@]}" tests/frame.m app/Frame.m vendor/libuvc/src/frame.c -o .build/frametest
.build/frametest
clang "${flags[@]}" tests/camera.m app/Frame.m app/Camera.m vendor/libuvc/src/*.c -o .build/cameratest
.build/cameratest
flags+=(-framework AVFoundation -framework AVFAudio -framework CoreVideo -framework IOKit)
clang "${flags[@]}" -framework CoreText tests/panel.m app/Panel.m app/Performance.m app/Movie.m -o .build/paneltest
.build/paneltest
if [ -d /System/iOSSupport/System/Library/Frameworks/UIKit.framework ]; then
    ios="$(xcrun --sdk macosx --show-sdk-path)/System/iOSSupport"
    clang -target "$(uname -m)-apple-ios15.0-macabi" -fobjc-arc -Wall -Werror -Iapp \
        -iframework "$ios/System/Library/Frameworks" -isystem "$ios/usr/include" \
        -Wl,-F,"$ios/System/Library/Frameworks" -L"$ios/usr/lib" -framework UIKit -framework CoreGraphics \
        -framework Foundation -framework QuartzCore -framework CoreText tests/overlay.m app/Panel.m -o .build/overlaytest
    .build/overlaytest
fi
for target in movie recorder performance; do
    clang "${flags[@]}" "tests/$target.m" app/Movie.m app/Performance.m -o ".build/${target}test"
    ".build/${target}test"
done
if command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null; then
    python3 tests/sync.py
fi
python3 tests/package.py
