# AViOS 3.1 recording guide

[Project and credits](../README.md) · [Illustrated guide](../downloads/AViOS-Guide.pdf) · [Patikra lietuviškai](../downloads/Extras/Patikra-LT.txt) · [USB error codes](../downloads/Extras/Help.txt)

AViOS is the new name for LiveView USB. Users have recorded sound and picture with the previous version on iPhone 7 (iOS 15.0.2) and iPhone 6s Plus (iOS 15.8.8) with Dopamine rootless, a Lightning to USB adapter, Nedis capture hardware and a Canon MV650i PAL. Version 3.1 targets the same devices. The tests on the build Mac use simulated capture devices. **Check a short recording and a longer sync test on your own rig before copying a tape.**

The app needs an accessible UVC video interface. RCA sound also needs a USB audio input recognized by iOS. The interface is in English. iOS supplies its permission, playback and share screens.

## Updating to 3.1

Export important clips first. Close the app and install over LiveView USB or AViOS 3.0. The package ID, bundle ID and container entitlement remain `lt.gytukas.liveviewusb`. The app uses the same keys for picture shape, input and each input’s delay. New files start with `AViOS `. Older `LiveView ` files stay in place and appear in the same list. No folder permission changes are needed.

Open **Info** even without a camera. The Clips line shows **Documents · Ready** or **Application Support · Ready** after creating and removing a tiny test file. Both are valid. If neither folder works, keep a screenshot of the location names and error codes in Info. Check that the phone is unlocked and has free space.

**Clips** lists accessible movies from both locations, newest first. Existing clips stay where they were. To export from Application Support, open the movie in Clips and select **Share or Save to Files**. Readable clips remain available if a folder later becomes read-only. App folders follow the [iOS file system layout](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html) and the installer registers the bundle through [uicache](https://github.com/ProcursusTeam/uikittools-ng/blob/main/uicache.m).

## First recording

1. Activate Dopamine. Open [`AViOS_3.1-1_iphoneos-arm64.deb`](../downloads/AViOS_3.1-1_iphoneos-arm64.deb) in Sileo or use Install in Filza. This updates earlier versions under the same package ID. No build tools are needed on the phone.
2. With the camera switched off, connect its composite output to the yellow Nedis socket and its audio outputs to white (left) and red (right). Use the camera's own power supply. Leave S-Video and SCART disconnected for this test.
   - **Panasonic AG-455** uses `VIDEO OUT` and `AUDIO OUT L/R`. Use camera mode for live video or VTR to play a tape. See the [connector reference](https://zzf-potsdam.de/sites/default/files/mitarbeiter/schein/technikreader_17102022.pdf#page=45).
   - **Canon MV650i** uses the STV-250N cable or one with the same pinout. Set `VCR SET UP → AV/PHONES → AV`. Use TAPE and CAMERA for live video or PLAY (VCR) for tape playback. Check standby if the camera turns off after five minutes. See the [Canon manual, pages 26 and 37–41](https://gdlp01.c-wss.com/gds/6/0900000656/01/MV650630IM-EN.pdf#page=37).
3. [Power the adapter](https://support.apple.com/en-am/111811) through its Lightning socket, plug the Nedis into USB-A, then connect it to the unlocked phone. Turn on the camera. Open AViOS and tap **Connect**. Move the camera to confirm the picture changes.
4. Choose **Video** for automatic or manual mode and 4:3 or 16:9. Tap the picture for full screen. Tap again to restore controls. The Stop button stays available while recording. **Still** saves the current frame at the USB input resolution to Photos.
5. In **Audio**, select **USB Audio** for the grabber, **iPhone Mic** for room sound or **Video Only** for silence. Grant microphone permission for either sound source. The L/R meters respond during READY as well as REC. Confirm the levels change with the tape playing. Tap **Record**, wait for REC, say a few words and clap on camera. Tap **Stop** and wait for **Saved to Clips**.
6. Open **Clips**, choose a take and tap **Play**. Use **Save to Photos** for a compatible copy or **Share or Save to Files** for the original QuickTime movie. **Delete permanently** removes the local file after confirmation. Export important clips before uninstalling via Sileo.

Keep AViOS open while recording. The app attempts to finish the take if it leaves the foreground, loses USB or the selected audio input, encounters a system interruption or runs low on storage. An explicit USB removal error triggers this immediately. A silent video stall times out after about 2.5 seconds. A hard shutdown or full disk can still damage a file. The recorder checks for at least 128 MiB of free space before recording and stops below this reserve. Allow plenty of extra space, particularly for Motion JPEG. Clips use `Documents/LiveView Clips` when writable, or `Library/Application Support/LiveView Clips` in the same app container. There is no network client or background uploader.

## Display and protection

- Tap the LCD to swap the counter and L/R on a short, narrow landscape panel, including during recording. The clock follows video timestamps while hidden. The taller 736×414 layout has room for both. The layout uses the available safe area after rotation.
- The line by the picture shows the negotiated USB format, size and nominal rate. The LCD shows the measured input rate during preview and file rate during recording. **D** or **DROP** counts missing USB sequence numbers and rejected frames, plus writer drops during the current take. Press **Info** for the separate counts. Units may differ with two fields per USB frame.
- The LCD shows estimated recording time after subtracting the 128 MiB reserve. AViOS starts with the H.264 target and expected audio bitrate. Once a movie has grown for five seconds it uses bytes written divided by clip duration, updated when the file grows. Fragmented writes and changing picture detail affect the estimate. A Motion JPEG estimate appears only after enough data is available. The app warns below 256 MiB or a minute of estimated time.
- The [battery reading](https://developer.apple.com/documentation/uikit/uidevice/batterylevel) has a bolt for charging or full power. Red text and outline mean 20% or less. Yellow fill means [Low Power Mode](https://developer.apple.com/documentation/foundation/processinfo/islowpowermodeenabled). Warnings at 10% and 5% leave recording running. **Info → Settings → Auto-save at 3%** is off by default. When enabled it tries to finish the clip at 3% or less while unplugged and blocks a new take until there is power or more charge. iOS can shut down before the next update.
- A serious or critical thermal state produces a warning. Stop and let the phone cool. Avoid charging or filming in direct sunlight.
- Choose **Info → Settings → Theme & icon** for Classic, Tiger Light or Leopard Dark. The controls are drawn on demand with Core Graphics. iOS handles the [alternate Home Screen icon](https://developer.apple.com/documentation/uikit/uiapplication/setalternateiconname(_:completionhandler:)). A theme can work even if icon changes are unavailable.

## Geek Mode

Tap **Info → Geek Mode** to show live measurements. Drag the dark panel by any part of it. Tap the picture outside the panel for full screen. You can move the panel during a take and after rotating the phone. VoiceOver users can adjust it up or down to cycle through the four corners. Tap **Info → Geek Mode** again to hide it. AViOS remembers visibility and position.

![Geek Mode over color bars in landscape, using sample data](AViOS-3.1-geek.png)

The [portrait example](AViOS-3.1-geek-portrait.png) shows the panel in another corner. The overlay appears only in the live interface. **Still** saves the source picture and **Record** receives the video before the display update. Screenshots of the phone screen will include the panel. Geek Mode starts off. It works with [Performance Logging](#performance-logging) off.

The display refreshes about once a second. A dash means a value is unavailable or still being measured. The top line shows preview size or recording time in minutes and seconds, accepted frame count and thermal state.

| Row | How to read it |
| --- | --- |
| **FPS** | **USB** counts received input frames. **UI** counts pictures sent to the preview. **REC** counts video frames accepted by the writer. Two-field processing can double UI and REC relative to USB. |
| **CPU** | **App** is AViOS CPU usage over the last update, with 100% per fully used core. **Peak** is the highest short sample in that update. AViOS samples about every 250 ms on a separate queue. **Sys** is the busy percentage across the whole phone. A short spike may be averaged out. |
| **DROP** | **USB** counts gaps in completed frame sequence numbers. **Bad** counts undecodable images. **REC** counts frames skipped by the recorder. **UI** counts skipped preview updates only. Counters start at connection for preview and reset for each take. |
| **A/V** | During preview this shows the selected audio source and delay. During recording it shows the change in mean audio end minus video end, plus gaps in the incoming sound. It takes about 12 seconds to get a first trend. |

After **Stop**, open **Info** and look under **Last recording**. Check the longest interval between accepted video timestamps and the time of the frame that ended it. At 25 fps a normal interval is about 40 ms. A long interval can also reflect irregular input timing. The summary distinguishes a full queue, a busy writer and repeated or backward timestamps. **Max wait** measures time before a queued picture reached the writer. **Submit** measures the slowest submission after the first frame, which opens the encoder.

AViOS can now hold up to four pictures during a brief stall. This can temporarily use memory for two more pictures than in 3.0. If the queue fills, AViOS skips new pictures so USB and sound can keep running.

If **UI** rises alone, check the exported movie before changing the capture mode. If **REC**, **USB** or **bad** rises, compare the affected time with CPU peaks, thermal state and audio gaps. A simultaneous CPU peak is a clue. For a repeatable comparison change one setting at a time. The summary stays available until the next successful take or app restart.

## Live audio levels

With a live picture, the app opens the selected audio input for metering. You can also select the input in **Audio** to check it without a picture. iOS may show its microphone indicator during preview. Only **Record** starts writing. **Video Only** disables audio capture. The app releases capture for clip playback, on stream loss and in the background.

| Display | What to check |
| --- | --- |
| USB IN | The selected USB input has a measurable signal. Check that the meters follow the tape. |
| USB QUIET | Audio samples are arriving at very low levels. Connect the camera’s white and red AUDIO OUT leads to the grabber. Hearing the camera speaker alone cannot verify the output. |
| NO INPUT | Check **Info** for the failure. Allow microphone access, check adapter power and select USB Audio again to retry. The phone must recognize USB sound separately from video. |
| MIC or MIC QUIET | The phone is measuring room sound from its microphone. Mono appears on both meters. |
| MUTE | Video Only is selected. |
| CHECKING or USB OFF | The app is opening the input or waiting for a live picture. |

The meters use the peaks of the captured PCM channels with a short decay. The selected audio session stays open through **Record**, **Stop** and saving. The standby audio is excluded from the movie. White is left and red is right on the [Nedis AV inputs](https://cdn.nedis.com/datasheets/VGRRU101BK_MAN_COMP_0122_web.PDF#page=1).

### Listening while filming

Choose **Audio → Live monitoring**. During a take, **Audio** opens these controls directly and keeps the recording input and delay fixed.

| Mode | Output |
| --- | --- |
| Off (default) | No live playback. The selected input still feeds the meters and recorder. |
| Headphones only | Wired headphones play automatically. With Bluetooth or USB headphones, check the device name and choose **Confirm output is headphones**. AViOS remembers one output ID locally. Use **Forget these headphones** if needed. |
| Always on | USB sound follows the single active iOS output at reduced volume on speakers. The iPhone microphone still requires headphones to limit feedback. |

Use headphones at low volume. A camera microphone can pick up sound from the phone and feed it back. AViOS checks the output and mutes playback on [route changes](https://developer.apple.com/documentation/avfaudio/responding-to-audio-route-changes). If the selected recording input disappears, the app attempts to save the take. If the device supports recording alone, monitoring can show **Output unavailable** while levels and recording continue.

Playback uses a separate bounded queue. If it fills, monitoring can skip a buffer. The [playback clock](https://developer.apple.com/documentation/avfoundation/avsamplebufferrendersynchronizer/setrate(_:time:athosttime:)) starts with a target lead of at least 40 ms, increased for slower outputs. Actual delay depends on capture buffering, scheduling and the output route. Check sync in the saved movie. Turning listening on or off does not apply the recording delay, change recorded gain or reconfigure the capture clock.

## Audio and video timing

Start with **Audio → Audio delay → Reset**. Film a clap. Play the saved clip through the phone speaker without Bluetooth. If the clap comes **37 ms before** the hands meet, enter **+37**. If it comes **37 ms after**, enter **−37**. Each input remembers its own whole number from −500 to +500 ms. Changes affect future recordings. **Info → Settings → ±20 ms buttons** adds step buttons beside the editable number.

Compare both ends of a long take. A fixed adjustment cannot correct a changing offset. The [sync test movie](../downloads/Extras/Sync-Check.mp4) lasts 12 seconds. Film it playing at low volume on another screen. Each of the 12 white flashes starts with a short tone. The player can add its own delay. A physical clap avoids that extra variable.

For a measured estimate, set delay to zero, fill the center of the picture with the second screen and film exactly one full playback in a quiet room. Start recording a second or two before the clip. Export the original and run the [sync checker](../downloads/Extras/check-sync.py) with Python 3 and FFmpeg on a computer. From the Extras directory, run the following command with the path to your take.

```sh
python3 check-sync.py "/path/to/recording.mov"
```

The checker reads the first 24 seconds. It compares 12 flashes against 1 kHz tones on their original timestamps. Positive measurements indicate **late** sound, so the proposed delay has the opposite sign. It rejects missing or irregular patterns. A flash is quantized to a video frame, which lasts 40 ms at 25 fps. Treat the median as a starting point for another test. The first and last three pairs help identify variation within the sample.

For a **15–30 minute drift check**, film one complete playback in the first 24 seconds and another in the last 24 seconds of the same take. Keep the screen, volume, audio route and player settings unchanged. Leave the picture dark and the audio quiet around each playback. Export the original movie, then run the following command.

```sh
python3 check-sync.py --drift "/path/to/long recording.mov"
```

The checker compares the two medians. A change of **+80 ms** means the sound arrived 80 ms later relative to the picture at the end. Consider frame duration and possible playback jitter before interpreting small differences. The live **A/V trend** instead compares the first and most recent complete five-second windows of track ends after a two-second warm-up. It uses timestamps at video submission. Buffer delivery, processing stalls and gaps can move that estimate. Use recorded flashes or claps to confirm an audible change.

- Video is timestamped at USB frame completion before decoding. Audio timestamps are mapped to the same host clock using [synchronizationClock](https://developer.apple.com/documentation/avfoundation/avcapturesession/synchronizationclock) on iOS 15.4 and later or [masterClock](https://developer.apple.com/documentation/avfoundation/avcapturesession/masterclock?language=objc) on earlier iOS 15. The first accepted picture sets time zero. Standby audio stays out of the movie. Overlapping PCM is trimmed at sample boundaries. If PCM is missing, a short gap is padded with silence to keep later sound in time. A long interruption ends the take. A missing picture leaves a gap without copying a frame.
- The [selected audio route](https://developer.apple.com/documentation/avfaudio/avaudiosession/currentroute) is checked during recording. Missing USB sound does not silently select the phone mic. The app asks for stereo on supported USB inputs and accepts mono or stereo. **Info** reports the actual input, channel count, sample rate, video codec and recorder frame skips.
- Movies contain the camera image without controls. The output uses square pixels and the selected aspect ratio. A 720×480 source becomes 640×480 in 4:3 or 854×480 in 16:9. The preferred format is H.264 with 48 kHz AAC for sound. If the writer cannot start that configuration, it can retry with Motion JPEG and uncompressed PCM before the first frame. This uses more space and some players may require export to Files.

## Fields and frame rates

A PAL tape has 50 fields per second. NTSC has about 59.94. A grabber can weave two fields, deinterlace internally, repeat frames or convert rates. The [Nedis VGRRU101BK guide](https://cdn.nedis.com/datasheets/VGRRU101BK_MAN_COMP_0122_web.PDF#page=1) lists MJPEG modes including 50 fps. A listed USB rate alone cannot establish that the camera delivered that many distinct images. AViOS shows the negotiated interval and [UVC interlace flags](https://blog.pdragon-lab.com/wp-content/uploads/2024/04/USB_Video_Payload_MJPEG_1.5.pdf#page=12) under **Info**. Some devices leave these flags unset.

1. With **Video → Deinterlacing → Off** selected, pan slowly across a doorway or railing. Look for horizontal comb teeth on moving edges. Leave progressive pictures and native 50 or 59.94 fps untouched.
2. Select **Check fields while panning**. AViOS compares 48 successive pairs using alternating scan lines. It reports likely order, no clear separation or an inconclusive result. Nearly identical pairs during continuous motion can indicate repeated frames. Pauses, static scenes, noise and fine patterns can mislead this test. The check never switches a filter for you.
3. For verified interlaced motion, try **Top field only** or **Bottom field only** to keep one instant per incoming frame. The missing lines are interpolated from the same field. This trades vertical detail for cleaner motion.
4. Two-field output is offered only for 25 or 30000/1001 fps input with even height and without an explicit single-field flag. It reconstructs a separate picture from each field, ordered half a frame apart. Choose **Top first** or **Bottom first** to match the field order. PAL can yield 50p and NTSC can yield 59.94p. Reverse field order if motion steps backwards. There is no frame duplication to hit a rate. Processing two pictures increases work and can cost frames on older phones. Select Off to bypass it. Choosing a different USB mode resets processing.
5. For another check, export a moving clip made with the filter off. On a computer, run [FFmpeg idet](https://ffmpeg.org/ffmpeg-filters.html#idet) and compare the classifications against the moving edges. If the result is ambiguous, keep the original signal.

```sh
ffmpeg -i take.mov -vf idet -frames:v 360 -an -f null -
```

## Performance logging

Use **Info → Settings → Performance Logging** to opt in. While AViOS is in the foreground it appends a row every five seconds plus events, including capture connection, disconnection, recording start and stop, cancellations and errors. A **capture_loss** row marks an update that detected new input, recorder or audio losses. Multiple losses within one update share a row. Check the changes in counters. Preview skips alone do not trigger this event. The choice persists across launches. After stopping, use **Share performance CSV…** to export a snapshot using the iOS share sheet. Turning logging off keeps the file for export.

The local file is `Library/Application Support/AViOS-3.1-Performance.csv`. Version 3.0 logs retain their original columns and can be exported through **Share 3.0 CSV…** when present. Measurements run on a serial queue separate from the capture writer. No images, sound, filenames or accessory names go into the CSV. It can include UTC timestamps from earlier sessions. Review it before sharing. Missing values are **N/A**. The first measurement needs a second sample to calculate rates.

| Columns | Interpretation |
| --- | --- |
| `utc`, `mode`, `event` | UTC time, state and event. A successful take uses the first accepted picture for its start and the end of capture for its stop. File finalization can finish later. |
| `process_cpu_pct`, `system_cpu_pct`, `gpu_pct` | Process CPU uses 100% per fully occupied core. System CPU uses non-idle ticks across the device. GPU utilization requires an accessible driver counter. |
| `app_cpu_peak_pct` | Highest app CPU sample in the most recent screen update window, normally about one second. A single sample covers roughly 250 ms. |
| `app_footprint_bytes`, `free_ram_bytes`, `process_write_Bps` | Physical footprint, free pages in bytes and process disk writes in bytes per second. Cached writes can arrive in bursts. Free RAM excludes reclaimable caches. |
| `battery_pct`, `charging`, `low_power`, `thermal`, `battery_current_mA`, `battery_temperature_raw` | Battery level and state, Low Power Mode and system thermal state. Charging includes a full battery on power. Optional battery registry readings may be absent. Temperature stays in the driver’s raw units. |
| `input_fps`, `display_fps`, `recording_fps` | Incoming USB frames, images handed to the screen and frames accepted by the writer per second. Display counts UI updates, which can differ from physical refreshes. |
| `usb_missing`, `invalid_frames`, `recorder_drops` | Cumulative USB sequence gaps, rejected images per connection and video drops per take. Missing data before USB frame assembly may be invisible. |
| `take_usb_missing`, `take_invalid`, `preview_skips` | Input losses since Record and skipped preview updates. The preview count is per connection outside a take and per take during recording. |
| `queue_drops`, `writer_busy`, `timestamp_drops` | Three parts of `recorder_drops`. Their sum is already included in the recorder total. |
| `max_wait_ms`, `max_submit_ms`, `longest_interval_ms`, `longest_at_s` | Peak queue wait and submission times, longest spacing of written pictures, and the time of the picture following that gap. All are per take. |
| `av_end_trend_ms` | Change between averaged track-end offsets, as described under [Audio and video timing](#audio-and-video-timing). |
| `decode_ms`, `field_ms`, `video_submit_ms`, `encoder_latency_ms` | Average decode, field processing and writer submission costs. Submission includes scaling and synchronous JPEG work. Hardware encoder completion latency stays N/A because the writer does not expose it. |
| `audio_buffer_drops`, `audio_gaps`, `av_end_delta_ms` | Rejected buffers and detected PCM gaps over 2 ms. The signed difference is the last accepted audio end minus the estimated video end, including any delay. Buffer cadence affects this number. Use a clap to measure actual sync. |
| `free_bytes`, `recording_bps`, `written_frames`, `duration_s` | Free storage, measured average container bitrate including sound and overhead, written frame count, and video duration. |
| Format and listening fields | USB format, size, interval in 100 ns units, interlace flags, processing, codec, saved size, sound source, actual input channels, sample rate, bit depth, recorded audio format, signed delay and selected monitoring mode. |
| `output_latency_ms`, `monitor_lead_ms` | Reported iOS output latency and the lead of an incoming sample over the playback clock while monitoring. Neither measures the entire analog-to-ear path. |

### On-device comparison

1. Keep the same phone, brightness, cable, external power, tape section, input, video mode and temperature between tests. Note the starting battery level and any power supply. Begin with monitoring and deinterlacing off.
2. With logging enabled, run at least 60 seconds of preview and 60 seconds of recording. Leave several five-second samples after each change. Repeat with headphones and then, for verified interlaced material, with field processing. Change one setting at a time.
3. Compare steady-state process CPU and memory, thermal changes, FPS, drops, audio gaps and output lead. Use longer equal runs on battery for energy estimates. External charging can mask consumption. A second recorder capturing a source click and headphone output together can measure actual listening delay.
4. Turn on **Geek Mode**. Record 15 or 30 minutes. Move the panel, rotate the phone and check that Stop stays accessible. Clap in view near the start and end, or use the [two-playback test](#audio-and-video-timing). After saving, check **Info → Last recording**, turn logging off and export the CSV. Confirm that the original movie and a still have no overlay.
5. Repeat with the panel and logging off under matching conditions. If the phone gets hot, sound breaks up or loss counts rise, switch off monitoring, return to unprocessed video or choose a smaller mode. Try a USB disconnect only on a short disposable take.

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

The result is `dist/AViOS_3.1-1_iphoneos-arm64.deb`. The prebuilt package stays in `downloads/`. Archive timestamps can change the SHA-256 of a local build. The ad hoc signed app lives at `/var/jb/Applications/LiveViewUSB.app` with platform and USB entitlements for the intended jailbreak. The package registers the app with uicache. There is no injected tweak or daemon.

The tests cover simulated USB through libuvc, frame decoding, field order, standby and recording, audio routes, battery warnings, storage, interruptions and the signed package. Run them as an ordinary user so the storage tests can reproduce Cocoa error 513 on a read-only Documents folder. They verify the fallback location and preservation of old files.

The layout test checks 8,112 overlay positions across 48 layouts. On Macs with UIKit the suite also tests dragging, hit testing, VoiceOver adjustments, position restoration and isolation of the source image. Other tests distinguish preview skips, invalid input and recording losses, check queue overflow and verify CSV export with both log formats.

With FFmpeg and ffprobe installed, the suite decodes the clips and compares tone and flash times. For five 30-minute timelines, allow several GB of temporary space and run these commands after the suite.

```sh
.build/movietest 4000 1800
python3 tests/sync.py 1800
```

The synthetic test skips video frames and verifies 1,800 flashes per rate at 25, 30000/1001, 30, 50 and 60000/1001 fps. The expected flash appears on the first frame at or after the tone. At 25 fps the simulated flash first appears 20 ms after the half-second mark, so this test adds 20 ms of audio delay. The 50 fps test drops an audio buffer each second and checks for drift. The 59.94 fps test uses −137 ms. These values belong to the fixtures. Start at zero with your own camera.

On the build Mac the native H.264/AAC writer was unavailable. The Motion JPEG/PCM fallback passed all five 30-minute cases. FFmpeg transcodes to H.264/AAC retained every video presentation timestamp and passed the same decoded timing checks. The `--drift` checker also detected a known −120 ms change between two playbacks in a separate 30-minute clip.

In a five-minute offscreen test with simulated USB transfers, the app received 8,990 frames, including three intentionally corrupt images. It saved all 8,987 valid frames. Moving the panel and briefly pausing the display produced 13 preview skips. Every decoded frame contained the same plain test image. In a separate test, three forced writer stalls produced three queue drops and three corresponding gaps in the movie.

Another test ran the recorder for 30 minutes at 30 fps with stereo audio, offscreen panel updates and CSV logging. All 54,000 decoded frames matched the reference images. All 1,800 flashes stayed aligned with their tones. The generator used scheduled timestamps and could catch up after delays, so a real USB device can behave differently.

These are synthetic checks. Actual iPhone encoding, analog latency, USB access, headset routing, battery reporting and icon switching still require [on-device checks](#on-device-comparison).

### Local processing measurements

The [optional field benchmark](../tests/fieldbench.m) isolates the line interpolation and image creation in `LVCreateFields`. On the arm64 build Mac, the median of five runs of 600 input frames each gave the following process CPU times. Each run warmed up for 20 frames. The source was a fixed synthetic striped picture. Decoding, drawing to the phone screen, recording, USB and monitoring are outside this measurement.

| Input | One field | Both fields |
| --- | ---: | ---: |
| 720×480 | 0.105 ms | 0.184 ms |
| 720×576 | 0.125 ms | 0.218 ms |

Both fields took about 1.75 times as much CPU time here. They also send twice as many images to the display and writer. Use the [on-device comparison](#on-device-comparison) to check actual iPhone load, heat and stability. To repeat a benchmark run after building the project on a Mac, use the commands below.

```sh
clang -Os -fobjc-arc -Wall -Werror -Ivendor/libuvc/include -Ivendor/libusb/libusb -Iapp \
  -framework Foundation -framework CoreGraphics -framework ImageIO -Wl,-dead_strip \
  tests/fieldbench.m app/Frame.m vendor/libuvc/src/frame.c -o .build/fieldbench
.build/fieldbench
```

## Optional phone tray

The [3D-printable tray](../cad/iPhone7-tray.stl) was designed around the dimensions of a [bare iPhone 7](https://support.apple.com/en-us/111943). See page 8 of the [illustrated guide](../downloads/AViOS-Guide.pdf). It has not been physically test-fitted. Regenerate with `python3 cad/tray.py` using NumPy, SciPy and trimesh.
