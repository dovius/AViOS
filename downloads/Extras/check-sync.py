"""Measure Sync-Check.mp4 filmed once, or once at each end of a long take."""
from pathlib import Path
from statistics import median
import math
import re
import subprocess
import sys


def samples(path, audio, tail=False):
    # Keep both tracks on the original timeline, including any non-zero start times.
    if audio:
        filters = ("aresample=8000,bandpass=f=1000:t=h:w=180,asetnsamples=n=16:p=0,"
                   "astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.RMS_level:file=-")
    else:
        filters = "crop=iw/2:ih/2,scale=16:16,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-"
    seek = ["-sseof", "-24"] if tail else []
    result = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-copyts", "-protocol_whitelist", "file,pipe",
                             *seek, "-t", "24", "-i", str(path.resolve()), "-map", "0:a:0" if audio else "0:v:0",
                             "-af" if audio else "-vf", filters, "-f", "null", "-"],
                            stdout=subprocess.PIPE, text=True, check=True)
    data = [(float(t), float(v)) for t,v in re.findall(r"pts_time:(\S+)\s+lavfi\.[^=\n]+=(\S+)", result.stdout)]
    if len(data)<12:
        raise ValueError("Missing video or audio measurements.")
    if tail and data[0][0]<23.9:
        raise ValueError("Use a take of at least 48 seconds with one full playback at each end.")
    return data


def pulses(data, audio):
    levels = sorted(level for _,level in data)
    base, high = median(levels), levels[int(.98*len(levels))]
    name = "tones" if audio else "flashes"
    if not math.isfinite(high) or high-base < (15 if audio else 35):
        raise ValueError(f"Too little contrast to identify the {name}.")
    threshold = high-9 if audio else (base+high)/2
    starts = []
    start = None
    for t,level in data:
        if level>=threshold and start is None:
            start = t
        if level<threshold and start is not None:
            if .035 <= t-start <= (.14 if audio else .23):
                starts.append(start)
            start = None
    if len(starts)!=12 or any(not .8 < b-a < 1.2 for a,b in zip(starts,starts[1:])):
        raise ValueError(f"Expected 12 evenly spaced {name}. Found {len(starts)}. Capture one full playback.")
    return starts


def measure(path, tail=False):
    video = samples(path, False, tail)
    flashes = pulses(video, False)
    tones = pulses(samples(path, True, tail), True)
    offsets = [1000*(tone-flash) for tone,flash in zip(tones,flashes)]
    frame_ms = 1000*median(b[0]-a[0] for a,b in zip(video,video[1:]))
    return offsets, frame_ms


def drift(path):
    first, frame = measure(path)
    last, final_frame = measure(path, tail=True)
    if max(first)-min(first)>2*frame or max(last)-min(last)>2*final_frame:
        raise ValueError("Sync varies by over two frames within a playback. Check the source and gaps.")
    return median(first), median(last), max(frame,final_frame)


if __name__ == "__main__":
    long_take = len(sys.argv)==3 and sys.argv[1]=="--drift"
    if (len(sys.argv)!=2 and not long_take) or not Path(sys.argv[-1]).is_file():
        sys.exit('Run python3 check-sync.py "short.mov" or python3 check-sync.py --drift "long.mov"')
    try:
        if long_take:
            start, end, frame = drift(Path(sys.argv[-1]))
            print(f"Median audio minus picture   start {start:+.1f} ms   end {end:+.1f} ms")
            print(f"Change {end-start:+.1f} ms. Positive means audio got later. One frame is about {frame:.1f} ms.")
            print("Playback timing and frame sampling can affect this measurement. Confirm with claps.")
            sys.exit(0)
        offsets, frame = measure(Path(sys.argv[1]))
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"Sync check inconclusive. {error}")
    delta = median(offsets)
    print("Audio minus picture in ms, positive means late sound")
    print("  ".join(f"{v:+.0f}" for v in offsets))
    print(f"Median {delta:+.0f} ms  |  First three {median(offsets[:3]):+.0f} ms  |  Last three {median(offsets[-3:]):+.0f} ms")
    print(f"One video frame spans about {frame:.1f} ms. Playback and camera timing affect the result.")
    if max(offsets)-min(offsets) > 2*frame or abs(delta)>500:
        print("Check the source, drops and clock stability before changing delay.")
    elif abs(delta) < frame/2:
        print("Within half a frame. Confirm with a physical clap.")
    else:
        print(f"If Audio delay was zero, try {-delta:+.0f} ms on a new take. Confirm with a clap.")
