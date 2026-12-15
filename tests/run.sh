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
clang "${flags[@]}" -framework CoreText tests/panel.m app/Panel.m -o .build/paneltest
.build/paneltest
for target in movie recorder; do
    clang "${flags[@]}" -framework AVFoundation -framework AVFAudio -framework CoreVideo \
        "tests/$target.m" app/Movie.m -o ".build/${target}test"
    ".build/${target}test"
done
if command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null; then
    python3 tests/sync.py
fi
python3 tests/package.py
