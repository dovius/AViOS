---
name: Hardware report
about: Share a working setup or help diagnose a capture problem
title: "[Hardware] "
---

Please omit serial numbers, personal details and private footage. Crop any screenshots to the relevant status lines.

## Setup

- AViOS or LiveView USB version shown in Info
- iPhone model, iOS version and jailbreak
- Adapter and power source
- Capture device model and USB vendor/product IDs from **Info**, if available
- Camera, output cable and video standard, if known

## What happened

- Does **Info** show a ready storage location?
- Which video mode produced a moving picture?
- Which audio source did you select? Did the meters follow playback?
- Could you record, play and export a short clip? Did sound stay in sync?
- Did the meters keep working before, during and after a take? Which monitoring mode and output did you use?
- What delay did you set? Compare a clap near the start and end of the same recording.
- Which deinterlacing setting and field check result did you get?
- How long was the take? In **Info → Geek Mode**, which DROP counters rose (USB, bad, REC, UI)? What did **Last recording** show for queue, writer, timestamps, CPU peak and longest frame interval?
- How did FPS, battery, thermal state and A/V trend change? If helpful, review and attach only the relevant rows around `capture_loss` from the optional performance CSV. It can contain UTC timestamps from earlier sessions.

If something failed, include the steps, the exact message and any relevant codes from **Info**.
