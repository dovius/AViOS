# LiveView USB 2.1 guide

[Project and credits](../README.md) · [Illustrated guide](../downloads/LiveViewUSB-Guide.pdf) · [USB error codes](../downloads/Extras/Help.txt)

**We recorded short clips with video and audio** on an iPhone 7 running **iOS 15.0.2 with Dopamine rootless**, using a powered Lightning to USB camera adapter and a Nedis VGRRU101BK. Before transferring a full tape, [check sync](#audio-and-video-timing) at the start and end of a longer test recording.

Your grabber needs an accessible UVC video interface and, for RCA sound, a USB audio input recognized by iOS. The [Nedis guide](https://cdn.nedis.com/datasheets/VGRRU101BK_MAN_COMP_0122_web.PDF#page=1) covers desktop capture.

The interface is in English. iOS supplies its own permission, playback and share screens.

## Updating to 2.1

If recording stopped because LiveView could not save “LiveView Clips” in “Documents”, close LiveView USB in the app switcher and install this package over the old version. Confirm **LiveView 2.1** appears at the top after relaunch. Leave the existing app and your files in place. There is no need to change folder permissions. The app now declares its own data container under the original bundle identifier.

Open **Info** even without a camera. The Clips line shows **Documents · Ready** or **Application Support · Ready** after creating and removing a tiny test file. Both are valid. If neither folder works, keep a screenshot of the location names and error codes in Info. Check that the phone is unlocked and has free space.

**Clips** lists accessible movies from both locations, newest first. Existing clips stay where they were. To export from Application Support, open the movie in Clips and select **Share or Save to Files**. Readable clips remain available if a folder later becomes read-only. App folders follow the [iOS file system layout](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html) and the installer registers the bundle through [uicache](https://github.com/ProcursusTeam/uikittools-ng/blob/main/uicache.m).

## First recording

1. Activate Dopamine. Open [`LiveViewUSB_2.1-1_iphoneos-arm64.deb`](https://github.com/dovius/LiveViewUSB/raw/refs/heads/main/downloads/LiveViewUSB_2.1-1_iphoneos-arm64.deb) in Sileo or use Install in Filza. This updates earlier versions under the same package ID. No build tools are needed on the phone.
2. With the camera switched off, connect its composite output to the yellow Nedis socket and its audio outputs to white (left) and red (right). Use the camera's own power supply. Leave S-Video and SCART disconnected for this test.
   - **Panasonic AG-455** uses `VIDEO OUT` and `AUDIO OUT L/R`. Use camera mode for live video or VTR to play a tape. See the [connector reference](https://zzf-potsdam.de/sites/default/files/mitarbeiter/schein/technikreader_17102022.pdf#page=45).
   - **Canon MV650i** uses the STV-250N cable or one with the same pinout. Set `VCR SET UP → AV/PHONES → AV`. Use TAPE and CAMERA for live video or PLAY (VCR) for tape playback. Check standby if the camera turns off after five minutes. See the [Canon manual, pages 26 and 37–41](https://gdlp01.c-wss.com/gds/6/0900000656/01/MV650630IM-EN.pdf#page=37).
3. [Power the adapter](https://support.apple.com/en-am/111811) through its Lightning socket, plug the Nedis into USB-A, then connect it to the unlocked phone. Turn on the camera. Open LiveView USB and tap **Connect**. Move the camera to confirm the picture changes.
4. Choose **Video** for automatic or manual mode and 4:3 or 16:9. Tap the picture for full screen. Tap again to restore controls. The Stop button stays available while recording. **Still** saves the current frame at the USB input resolution to Photos.
5. In **Audio**, select **USB Audio** for the grabber, **iPhone Mic** for room sound or **Video Only** for silence. Grant microphone permission for either sound source. The L/R meters respond during READY as well as REC. Confirm the levels change with the tape playing. Tap **Record**, wait for REC, say a few words and clap on camera. Tap **Stop** and wait for **Saved to Clips**.
6. Open **Clips**, choose a take and tap **Play**. Use **Save to Photos** for a compatible copy or **Share or Save to Files** for the original QuickTime movie. **Delete permanently** removes the local file after confirmation. Export important clips before uninstalling via Sileo.

Keep LiveView open while recording. Leaving the app, losing the stream, switching sound routes, an audio interruption or low disk space triggers an attempt to finish the take. A hard shutdown or full disk can still damage a file. The recorder checks for at least 128 MiB of free space before recording and stops below this reserve. Allow plenty of extra space, particularly for Motion JPEG. Clips use `Documents/LiveView Clips` when writable, or `Library/Application Support/LiveView Clips` in the same app container. There is no network client or background uploader.

## Live audio levels

With a live picture, the app opens the selected audio input for metering. iOS may show its microphone indicator during preview. Only **Record** starts writing. **Video Only** disables audio capture. The app closes the meter while playing a clip, when it loses the picture and in the background. Live levels do not route tape audio to the phone speaker.

| Display | What to check |
| --- | --- |
| USB IN | The selected USB input has a measurable signal. Check that the meters follow the tape. |
| USB QUIET | Audio samples are arriving at very low levels. Connect the camera’s white and red AUDIO OUT leads to the grabber. Hearing the camera speaker alone cannot verify the output. |
| NO INPUT | Check **Info** for the failure. Allow microphone access, check adapter power and select USB Audio again to retry. The phone must recognize USB sound separately from video. |
| MIC or MIC QUIET | The phone is measuring room sound from its microphone. Mono appears on both meters. |
| MUTE | Video Only is selected. |
| CHECKING or USB OFF | The app is opening the input or waiting for a live picture. |

The meters use the peaks of the captured PCM channels with a short decay. The same sound session feeds the movie after **Record**. Preview samples are discarded. White is left and red is right on the [Nedis AV inputs](https://cdn.nedis.com/datasheets/VGRRU101BK_MAN_COMP_0122_web.PDF#page=1).

## Audio and video timing

Start with the Audio delay at zero. Play your clap through the phone speaker without Bluetooth. If you hear the clap **before** the hands meet, add 20 ms. If you hear it **after**, subtract 20 ms. Tap the number to reset. Each input remembers its own value from −500 to +500 ms. A change affects future recordings. Compare both ends of a long take. A fixed adjustment cannot correct a changing offset.

The [sync test movie](../downloads/Extras/Sync-Check.mp4) lasts 12 seconds. Play it on a second screen at low volume and film it. Each of the 12 white flashes starts with a short tone. The player can add its own delay. A physical clap avoids that extra variable.

- Video is timestamped at USB frame completion before decoding. The app maps audio timestamps from the [capture session clock](https://developer.apple.com/documentation/avfoundation/avcapturesession/masterclock?language=objc) to the same host clock. A missed picture leaves a gap in the timeline. The app uses the first accepted video frame as time zero and trims audio that precedes it.
- The [selected audio route](https://developer.apple.com/documentation/avfaudio/avaudiosession/currentroute) is checked during recording. Missing USB sound does not silently select the phone mic. The app asks for stereo on supported USB inputs and accepts mono or stereo. **Info** reports the actual input, channel count, sample rate, video codec and recorder frame skips.
- Movies contain the camera image without controls. The output uses square pixels and the selected aspect ratio. A 720×480 source becomes 640×480 in 4:3 or 854×480 in 16:9. The preferred format is H.264 with 48 kHz AAC for sound. If the writer cannot start that configuration, it can retry with Motion JPEG and uncompressed PCM before the first frame. This uses more space and some players may require export to Files.

## Troubleshooting

The [original LiveView package](https://github.com/danylokos/LiveView/blob/ebc3beccfab807b4921d1b4dff0dc84a3c23fd02/LiveView-iOS/debian/control) is marked `iphoneos-arm`. The [rootless package scheme](https://theos.dev/docs/rootless) uses `iphoneos-arm64` and `/var/jb`. A package architecture mismatch does not establish that the executable is 32-bit. Avoid forcing the old package. The warning about a missing Maintainer field in another package is separate.

- If the icon is missing after reboot, activate Dopamine and check Sileo for `lt.gytukas.liveviewusb`. See the [installation and icon registration commands](../downloads/Extras/Help.txt).
- To check USB without the camera, tap **Connect**, open **Info** and look for the extra vendor and product ID when the grabber is attached. USB detection alone cannot confirm a compatible UVC interface or USB sound input.
- If the picture stays black, blue or monochrome, check the composite cable and TV standard. Try a listed MJPEG 640×480 mode, then YUY2 or UYVY. The USB frame rate does not establish the analog standard. Test the same camera and cables with OBS on a computer using Video Capture Device → AV-USB 2.0.
- If a take has no audible sound, check white and red, mic permission and the L/R meters during REC. Test **iPhone Mic** separately. If needed, keep a screenshot of **Info** and note the camera, video mode, sound source and test results.

For a BTS LDK-90 or another broadcast camera, confirm that its particular output provides composite CVBS before using a 75 Ω BNC to RCA video cable. The connector shape alone is insufficient. Genlock, sync, SDI and triax are incompatible with this composite input.

## Build and verification

Run the following from the repository root on macOS with Apple Command Line Tools (tested with Apple clang 21) and Python 3. The first build fetches pinned iOS 15.6 linker stubs and two OpenGLES headers from [theos/sdks](https://github.com/theos/sdks/tree/0222fd5413cf4b9af096f37b4621afa2688572f7) and checks `package/sdk.sha256`. The Mac SDK supplies the Darwin USB and UIKit headers. The executable links to iOS system frameworks only.

```sh
./build.sh
./tests/run.sh
```

The result is `dist/LiveViewUSB_2.1-1_iphoneos-arm64.deb`. The prebuilt package stays in `downloads/`. Archive timestamps can change the SHA-256 of a local build. The ad hoc signed app lives at `/var/jb/Applications/LiveViewUSB.app` with platform and USB entitlements for the intended jailbreak. The package registers the app with uicache. There is no injected tweak or daemon.

The tests cover frame decoding, simulated USB through libuvc, mode selection, interruption and disconnect paths, 48 screen layouts, real movie writing, live mono and stereo meters, silent and isolated PCM channels, preview-to-record handoff, mock audio routes, low disk space and the final signed package. Storage tests reproduce Cocoa error 513 on a read-only Documents folder, record through the fallback, check both folders being unavailable and confirm that older files are preserved. Run them as an ordinary user so the storage permission tests can reproduce a denied write. With FFmpeg and ffprobe installed, the suite also decodes the clips to compare measured tone and flash times. After running the suite, a longer test can be run with the following commands.

```sh
.build/movietest 8000 120
python3 tests/sync.py 120
```

The synthetic test skips video frames and checks 120 flashes at 30, 25 and 30000/1001 fps. The expected flash time is the first video frame on or after the tone. At 25 fps the simulated flash first appears 20 ms after the half-second mark, so this test adds 20 ms of audio delay. That value is specific to the test. Start at zero with your own camera.

On the build Mac the native H.264/AAC encoder path was unavailable. The Motion JPEG/PCM fallback passed the 120-second test at 25, 30000/1001 and 30 fps. A separate FFmpeg H.264/AAC transcode passed the same timing check. These tests do not measure analog input latency, iPhone encoder performance, USB permission or actual playback on the phone.

## Optional phone tray

The [3D-printable tray](../cad/iPhone7-tray.stl) was designed around the dimensions of a [bare iPhone 7](https://support.apple.com/en-us/111943). See page 5 of the [illustrated guide](../downloads/LiveViewUSB-Guide.pdf). It has not been physically test-fitted. Regenerate with `python3 cad/tray.py` using NumPy, SciPy and trimesh.
