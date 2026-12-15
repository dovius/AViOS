# LiveView USB

Use a jailbroken iPhone as a field monitor and recorder for an analog camcorder. Connect a USB capture device, check the picture and stereo levels, then save a QuickTime movie on the phone.

[**Download 2.1 for rootless iOS (.deb)**](https://github.com/dovius/LiveViewUSB/raw/refs/heads/main/downloads/LiveViewUSB_2.1-1_iphoneos-arm64.deb) · [Illustrated setup guide (PDF)](downloads/LiveViewUSB-Guide.pdf) · [Full project with source (ZIP)](https://github.com/dovius/LiveViewUSB/archive/refs/heads/main.zip)

Inspired by [Danylo Kostyshyn’s LiveView](https://github.com/danylokos/LiveView) and [his article on USB camera access](https://danylokos.github.io/0x05/). LiveView USB is an independent implementation. It uses its own app code and package identifier.

![LiveView 2.1 in landscape with color bars, a recording counter and left and right audio meters](docs/LiveViewUSB-2.1-Landscape.png)

*Recording view rendered by the [interface test](tests/panel.m) with a test pattern. [See the portrait view](docs/LiveViewUSB-2.1-Portrait.png).*

## What you need

- **Phone** — The target is an iPhone 7 on iOS 15.0.2 with Dopamine rootless. The installer uses `iphoneos-arm64` and requires an active jailbreak.
- **Capture device** — A powered Lightning to USB camera adapter and a grabber with an accessible USB Video Class (UVC) interface. USB sound also needs a separate audio input that iOS recognizes.
- **Camera** — Composite video and analog audio outputs. The [wiring guide](docs/guide.md#first-recording) covers the Panasonic AG-455 and Canon MV650i with a Nedis VGRRU101BK.

**Hardware testing is still needed.** Version 2.1 passed Mac tests with simulated inputs. The complete iPhone, adapter and Nedis setup still needs a recording and playback check. Try ten seconds before committing to a whole tape.

## Make your first recording

1. Close LiveView USB and activate Dopamine. Install the [2.1 package](downloads/LiveViewUSB_2.1-1_iphoneos-arm64.deb) in Sileo or Filza. If updating, install over the existing app. Look for **LiveView 2.1** at the top and **Ready** next to the storage location in **Info**.
2. Connect yellow for video, white for left audio and red for right. Power the adapter, attach the grabber, then connect it to the unlocked phone. Start playback and tap **Connect**.
3. Choose **Audio → USB Audio**, allow microphone access and watch the L/R meters. You can also choose **iPhone Mic** for room sound or **Video Only** for silence.
4. Tap **Record**, wait for **REC**, then tap **Stop** after ten seconds. Wait for **Saved to Clips**. Open **Clips** to play the take, save to Photos or share the original movie.

| If you see | Check |
| --- | --- |
| **USB QUIET** | Samples are arriving. Check both AUDIO OUT cables and watch the meters as you pause and play the tape. |
| **NO INPUT** | Open **Info**. Check microphone access, adapter power and whether iOS sees a USB audio input. |
| **Clips storage unavailable** | Check the version and the storage codes in **Info**. Version 2.1 tries both Documents and Application Support. [Storage help](docs/guide.md#updating-to-21) |

For a sync check, film a clap or the [flash and beep test](downloads/Extras/Sync-Check.mp4). Adjust the delay in **Audio** in 20 ms steps, up to 500 ms in either direction. [How to check timing](docs/guide.md#audio-and-video-timing)

## More resources

- [Recording guide and troubleshooting](docs/guide.md) · [USB error codes](downloads/Extras/Help.txt)
- [Printable iPhone 7 tray](cad/iPhone7-tray.stl) · [Tray source](cad/tray.py) — the mesh has been checked and physical fit is unverified.
- [Report your hardware results](https://github.com/dovius/LiveViewUSB/issues/new?template=hardware-report.md) — successful setups and failures both help.

## Build and test

On macOS, install Apple Command Line Tools and Python 3. FFmpeg and ffprobe enable the decoded audio/video timing tests. From the project root, run as a regular user.

```sh
./build.sh
./tests/run.sh
```

The build fetches pinned iOS linker stubs and headers, verifies their hashes and writes the package to `dist/`. See [build details and test coverage](docs/guide.md#build-and-verification) for the longer sync test.

The published [2.1-1 package](downloads/LiveViewUSB_2.1-1_iphoneos-arm64.deb) has SHA-256 `43cf86e66cf684684794dc3d725b9b287c9d8c2643dc82b9c39d072d92c1c5a3`.

## Credits and licensing

The original LiveView USB code, documentation and tray design are available under the [MIT License](LICENSE). Thanks to [@danylokos](https://github.com/danylokos) for demonstrating USB camera access on a jailbroken iPhone. This repository contains no code or binaries from the original LiveView app.

The bundled USB libraries retain their own licenses.

- [libusb 1.0.30](https://github.com/libusb/libusb/tree/87a55632db62c9bdc58cd31d3ccfa673f1bb017f) · [LGPL 2.1 or later](vendor/libusb/COPYING) · [Authors](vendor/libusb/AUTHORS). The Darwin backend skips macOS driver detachment on iOS and opens devices without asking sibling audio clients to close.
- [libuvc 0.0.9](https://github.com/libuvc/libuvc/tree/448d78b9aa4f54172c1ca5b5d1b4a6b9b93f7957) · [BSD 3-Clause](vendor/libuvc/LICENSE.txt). The included subset adjusts composite input parsing, interface checks, timeouts and short transfers, and skips the optional status endpoint. The bundled [utlist header](vendor/libuvc/include/utlist.h) carries Troy D. Hanson’s license.

The installer contains the USB library notices in `Licenses.txt`. The [source tree](vendor/) and [build script](build.sh) allow you to modify and relink the statically linked libraries. You may modify the application for your own use and reverse engineer it to debug changes to libusb under the LGPL.
