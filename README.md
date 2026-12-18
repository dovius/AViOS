# AViOS 3.1

AViOS turns a jailbroken iPhone into a field monitor and recorder for an analog camcorder. Connect a USB capture device, check the picture and stereo levels, then record a QuickTime movie on the phone.

[**Install AViOS 3.1 for rootless iOS (.deb)**](downloads/AViOS_3.1-1_iphoneos-arm64.deb) · [Illustrated guide (PDF)](downloads/AViOS-Guide.pdf) · [Patikra lietuviškai](downloads/Extras/Patikra-LT.txt)

**Upgrading from LiveView USB or AViOS 3.0?** Export important recordings, close the app and install over it. The package and bundle ID remain `lt.gytukas.liveviewusb`. AViOS reads the same preferences and both existing clip folders. There is no need to uninstall or change folder permissions.

LiveView USB users report successful capture on iPhone 7 with iOS 15.0.2 and iPhone 6s Plus with iOS 15.8.8 under Dopamine rootless. This 3.1 build has passed local tests on a Mac. Its performance and sync on the two phones still need a [hardware check](docs/guide.md#on-device-comparison).

![AViOS Geek Mode showing separate USB, preview and recorder counts on a test pattern](docs/AViOS-3.1-geek.png)

*The [interface test](tests/panel.m) draws these example values. See [Geek Mode in portrait](docs/AViOS-3.1-geek-portrait.png), [Classic](docs/AViOS-3.0-landscape.png), [compact L/R](docs/AViOS-3.0-levels.png), [Tiger Light](docs/AViOS-3.0-tiger.png) and [Leopard Dark](docs/AViOS-3.0-leopard.png).*

## Live diagnostics

Tap **Info → Geek Mode** and drag the panel anywhere on the live picture, including while recording in full screen. AViOS remembers its position. Movies and stills stay clean. The panel starts off and works independently of CSV logging.

**UI** skips affect preview. **REC** counts pictures the recorder skipped. **USB** and **bad** count missing and invalid input frames. After **Stop**, open **Info → Last recording** to see where losses occurred. The recorder can now hold four pictures through a brief stall, enough for two pairs of fields.

For a [15–30 minute test](docs/guide.md#on-device-comparison), enable **Info → Settings → Performance Logging** and compare claps at both ends. [Geek Mode](docs/guide.md#geek-mode) reports CPU peaks and changes in track timing. A recorded clap or the [flash and beep test](docs/guide.md#audio-and-video-timing) checks actual sync.

## First recording

1. Activate Dopamine and open the [installer](downloads/AViOS_3.1-1_iphoneos-arm64.deb) in Sileo or Filza. Open **Info** and look for **AViOS 3.1** and a **Ready** storage location.
2. Connect composite video to yellow and stereo sound to white (left) and red (right). Power the Lightning to USB adapter, attach a UVC grabber with an iOS audio input, then connect it to the unlocked phone. [Camera and Nedis wiring](docs/guide.md#first-recording)
3. Play the tape and tap **Connect**. Choose **Audio → USB Audio**, allow microphone access and watch L/R. If the compact landscape LCD shows only time, tap it. Tap again to restore the timer. Tap the picture for full screen.
4. Tap **Record**, wait for **REC** and clap on camera. Tap **Stop** and wait for **Saved to Clips**. Open **Clips** to play, save to Photos or share the original movie.

## Controls

| Control | How to use it |
| --- | --- |
| **Audio** | Check continuous L/R for the selected input before, during and after a take. Choose **Live monitoring** to listen on headphones. Playback defaults to Off. |
| **Audio → Audio delay** | Enter a signed integer from −500 to +500 ms. Positive values delay early sound. Enable optional ±20 ms buttons under **Info → Settings**. [Check timing](docs/guide.md#audio-and-video-timing) |
| **LCD and Info** | See battery, power, storage, estimated time left, FPS and dropped frames. Battery warnings at 10% and 5% leave recording running. Optional auto-save at 3% requires an unplugged phone. |
| **Video → Deinterlacing** | Check motion first. Try one field or both fields in the right order for verified interlaced footage. 50p and 59.94p require distinct fields in 25 or 29.97 fps input. [Field check](docs/guide.md#fields-and-frame-rates) |
| **Info → Settings** | Choose Classic, Tiger Light or Leopard Dark with matching icons. Enable **Performance Logging** for a test and **Share performance CSV** afterwards. [Read the measurements](docs/guide.md#performance-logging) |

## More resources

- [Recording guide and troubleshooting](docs/guide.md) · [USB error codes](downloads/Extras/Help.txt) · [Flash and beep test](downloads/Extras/Sync-Check.mp4) · [Measure a test clip](downloads/Extras/check-sync.py)
- [Printable iPhone 7 tray](cad/iPhone7-tray.stl) · [Tray source](cad/tray.py) — the mesh has been checked and physical fit is unverified.
- [Report your hardware results](https://github.com/dovius/AViOS/issues/new?template=hardware-report.md) — successful setups and failures both help.

## Build and test

On macOS, install Apple Command Line Tools and Python 3. FFmpeg and ffprobe enable the decoded audio/video timing tests. From the project root, run as a regular user.

```sh
./build.sh
./tests/run.sh
```

The build fetches pinned iOS linker stubs and headers, verifies their hashes and writes the package to `dist/`. See [build details and test coverage](docs/guide.md#build-and-verification) for the longer sync test.

The included **3.1-1** installer has SHA-256 `d46eb3f302faf73e6067286bd111390dfa9c3f72a5f8d582c1179d7c23871c44`.

## Credits and licensing

Inspired by [Danylo Kostyshyn’s LiveView](https://github.com/danylokos/LiveView) and [his article on USB camera access](https://danylokos.github.io/0x05/). AViOS, formerly LiveView USB, is an independent implementation. This repository contains no code or binaries from the original LiveView app.

The AViOS application code, documentation and tray design are available under the [MIT License](LICENSE).

The bundled USB libraries retain their own licenses.

- [libusb 1.0.30](https://github.com/libusb/libusb/tree/87a55632db62c9bdc58cd31d3ccfa673f1bb017f) · [LGPL 2.1 or later](vendor/libusb/COPYING) · [Authors](vendor/libusb/AUTHORS). The Darwin backend skips macOS driver detachment on iOS and opens devices without asking sibling audio clients to close.
- [libuvc 0.0.9](https://github.com/libuvc/libuvc/tree/448d78b9aa4f54172c1ca5b5d1b4a6b9b93f7957) · [BSD 3-Clause](vendor/libuvc/LICENSE.txt). The included subset adjusts composite input parsing, interface checks, timeouts, short transfers and disconnect handling. It skips the optional status endpoint and synchronizes event shutdown with USB transfer cancellation. The bundled [utlist header](vendor/libuvc/include/utlist.h) carries Troy D. Hanson’s license.

The installer contains the USB library notices in `Licenses.txt`. The [source tree](vendor/) and [build script](build.sh) allow you to modify and relink the statically linked libraries. You may modify the application for your own use and reverse engineer it to debug changes to libusb under the LGPL.
