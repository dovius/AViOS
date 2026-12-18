"""Measure decoded flash and tone timestamps at different video rates with skipped frames."""
from pathlib import Path
import json
import math
import re
import runpy
import subprocess as sp
import sys
import tempfile


def check(path, seconds, delay_ms, channels, wide=False, interval=1/30):
    meta = json.loads(sp.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", path]))
    video = next(t for t in meta["streams"] if t["codec_type"] == "video")
    audio = next((t for t in meta["streams"] if t["codec_type"] == "audio"), None)
    assert video["codec_name"] in ("h264", "mjpeg")
    assert video["width"] == (854 if wide else 640) and video["height"] == 480
    assert abs(float(video["duration"]) - seconds) < interval + 0.002
    assert (audio["channels"] if audio else 0) == channels
    if path.suffix == ".mov":
        pixels = sp.check_output(["ffmpeg", "-v", "error", "-i", path, "-frames:v", "1",
                                  "-vf", "scale=16:12", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])
        assert pixels[0] > 170 and max(pixels[1:3]) < 50 and max(pixels[-48:]) < 50, "orientation"
    if not channels:
        print("OK  ", path.name, "video only")
        return
    assert audio["codec_name"] == "aac" or audio["codec_name"].startswith("pcm_")
    result = sp.run(["ffmpeg", "-hide_banner", "-nostats", "-i", path, "-vf",
                     "blackdetect=d=0.15:pix_th=0.25:pic_th=0.95", "-af",
                     "silencedetect=n=-25dB:d=0.1", "-f", "null", "-"],
                    stderr=sp.PIPE, check=True, text=True)
    flashes = [float(t) for t in re.findall(r"black_end:([.\d]+)", result.stderr) if float(t) < seconds-0.1]
    # silencedetect also emits silence_end at audio EOF, which can precede video EOF for negative delay.
    end = min(seconds, float(audio["start_time"]) + float(audio["duration"]))
    tones = [float(t) for t in re.findall(r"silence_end: ([.\d]+)", result.stderr) if float(t) < end-0.1]
    assert len(tones) == len(flashes) == seconds, (len(tones), len(flashes), seconds)
    # A pulse between two exposures first appears in the following video frame.
    expected = [math.ceil((n+0.5)/interval-1e-8)*interval for n in range(seconds)]
    assert all(abs(t-v) < 0.002 for t, v in zip(expected, flashes)), flashes
    offsets = [(s-v)*1000 for s, v in zip(tones, flashes)]
    error = max(abs(ms - delay_ms + (expected[n] - n - 0.5)*1000)
                for n, ms in enumerate(offsets))
    print(f"OK   {path.name}  {video['codec_name']} + {audio['codec_name']}   "
          f"{seconds} flashes  delay {delay_ms:+} ms  measured {min(offsets):+.3f}..{max(offsets):+.3f} ms  "
          f"max timing error {error:.3f} ms")
    assert error < (0.1 if audio["codec_name"].startswith("pcm_") else 4), offsets


long_duration = int(sys.argv[1]) if len(sys.argv) > 1 else 7
for name, duration, offset, channels, wide in (("sync", long_duration, 0, 2, False),
        ("late", 3, 120, 1, True), ("early", 3, -80, 2, False), ("silent", 1, 0, 0, False)):
    check(Path(".build") / (name + ".mov"), duration, offset, channels, wide)
check(Path(".build/pal.mov"), long_duration, 20, 2, interval=1/25)
check(Path(".build/ntsc.mov"), long_duration, 0, 2, interval=1001/30000)
check(Path(".build/pal50.mov"), long_duration, 43, 2, interval=1/50)
check(Path(".build/ntsc60.mov"), long_duration, -137, 2, interval=1001/60000)
if len(sys.argv) > 2:
    check(Path(sys.argv[2]), long_duration, 0, 2)

# The live meter hears a tone before Record. Only the later test pulse belongs in the movie.
standby = Path(".build/standby.mov")
if standby.exists():
    meta = json.loads(sp.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", standby]))
    assert next(t for t in meta["streams"] if t["codec_type"] == "audio")["channels"] == 2
    result = sp.run(["ffmpeg", "-hide_banner", "-nostats", "-i", standby, "-vn", "-af",
                     "silencedetect=n=-25dB:d=0.05", "-f", "null", "-"],
                    stderr=sp.PIPE, check=True, text=True)
    starts = [float(t) for t in re.findall(r"silence_start: ([.\d]+)", result.stderr)]
    ends = [float(t) for t in re.findall(r"silence_end: ([.\d]+)", result.stderr)]
    assert len(starts) == len(ends) == 2 and ends[0]-starts[0] > .1 and .015 < starts[1]-ends[0] < .060
    print("OK   Standby to Record, stereo and a single post-Record pulse")

# Run the field check on actual muxed timestamps, including a non-zero audio start.
extras = Path(__file__).resolve().parents[1] / "downloads" / "Extras"
checker = runpy.run_path(str(extras / "check-sync.py"))
measure = checker["measure"]
reference = extras / "Sync-Check.mp4"
with tempfile.TemporaryDirectory() as folder:
    for offset in (0, 43, -137):
        clip = reference if not offset else Path(folder) / f"{offset}.mov"
        if offset:
            sp.run(["ffmpeg", "-v", "error", "-i", reference, "-itsoffset", str(offset/1000),
                    "-i", reference, "-map", "0:v:0", "-map", "1:a:0", "-c", "copy",
                    "-movie_timescale", "60000", clip], check=True)
        measured, frame = measure(clip)
        assert len(measured)==12 and max(abs(v-offset) for v in measured)<4 and 33<frame<34
    try:
        measure(Path(".build/silent.mov"))
    except ValueError:
        pass
    else:
        raise AssertionError("An incomplete test must not suggest a delay")
    try:
        checker["drift"](reference)
    except ValueError:
        pass
    else:
        raise AssertionError("A single playback cannot measure long-term drift")
    clip = Path(folder) / "drift.mov"
    sp.run(["ffmpeg", "-v", "error", "-i", reference, "-i", reference, "-filter_complex",
            "[0:v]scale=160:120,tpad=stop_duration=36[intro];[1:v]scale=160:120[end];"
            "[intro][end]concat=n=2:v=1:a=0[v];[1:a]adelay=48080:all=1[late];[0:a][late]amix=inputs=2:normalize=0[a]",
            "-map", "[v]", "-map", "[a]", "-c:v", "mjpeg", "-c:a", "pcm_s16le", clip], check=True)
    first, last, frame = checker["drift"](clip)
    assert abs(first)<4 and abs(last-80)<4 and 33<frame<34, (first, last, frame)
print("OK   Field sync check, 12 pulses, both signs and incomplete capture")
print("OK   Drift check, two separate playbacks, +80 ms shift and short-clip rejection")
