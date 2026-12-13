#!/usr/bin/env python3
"""Rebuild the App Store uploads and review images from the tracked originals."""

import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from imageio_ffmpeg import get_ffmpeg_exe


MEDIA = Path(__file__).resolve().parent
ORIGINALS = MEDIA / "Simulator Originals"


def preview_filters(markers, width, height):
    # Discard the Simulator launch and time the captions to the recorded UI changes.
    start = markers["dashboard"] - 0.10
    band = round(height * 0.061)
    margin = round(height * 0.006)
    font_size = round(width * 0.0405)
    underline = round(width * 0.068)
    filters = [
        "fps=30",
        f"trim=start={start:.3f}",
        "setpts=PTS-STARTPTS",
        "colorspace=all=bt709:format=yuv420p",
        f"scale={width - 20}:{height - band - margin}:force_original_aspect_ratio=decrease:"
        "force_divisible_by=2:flags=lanczos",
        f"pad={width}:{height}:(ow-iw)/2:{margin}:color=0x0B2029",
        "setsar=1",
        "tpad=stop_mode=clone:stop_duration=2.3",
        f"drawbox=x=(iw-{underline})/2:y=ih-{band - 14}:w={underline}:h=3:color=0x71ECD5:t=fill",
    ]
    captions = [
        (0, "Know your fuel costs"),
        (markers["editor"] - start - 0.43, "Enter any two fuel values"),
        (markers["calculated"] - start + 0.06, "The total calculates automatically"),
        (markers["saved"] - start + 0.51, "See mileage and cost per mile"),
        (markers["trends"] - start + 0.20, "Explore your MPG trends"),
        (markers["history"] - start + 0.15, "Browse your fill-up history"),
    ]
    for index, (begin, text) in enumerate(captions):
        enabled = f"gte(t,{begin:.3f})"
        if index + 1 < len(captions):
            enabled += f"*lt(t,{captions[index + 1][0]:.3f})"
        filters.append(
            f"drawtext=fontfile=/System/Library/Fonts/SFNS.ttf:text='{text}':fontsize={font_size}:"
            f"fontcolor=0xF5FFFD:x=(w-tw)/2:y=h-{band}+({band}-th)/2+6:enable='{enabled}'"
        )
    return ",".join(filters)


def render_preview(output, device, width, height):
    source = ORIGINALS / device
    markers = json.loads((source / "video-markers.json").read_text())
    video = output / f"PumpTally-App-Preview-{width}x{height}.mp4"
    subprocess.run(
        [
            get_ffmpeg_exe(), "-nostdin", "-loglevel", "error",
            "-i", source / "source-preview.mov",
            "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000",
            "-map", "0:v:0", "-map", "1:a:0", "-shortest",
            "-vf", preview_filters(markers, width, height),
            "-c:v", "libx264", "-preset", "medium", "-profile:v", "high", "-level:v", "4.0",
            "-b:v", "11M", "-minrate", "11M", "-maxrate", "11M", "-bufsize", "22M",
            "-x264-params", "nal-hrd=cbr:filler=1:force-cfr=1", "-pix_fmt", "yuv420p",
            "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
            "-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-movflags", "+faststart",
            video,
        ],
        check=True,
    )


def main():
    # Finish rendering before replacing any local exports. Each replacement is atomic.
    build = MEDIA.parents[1] / "build"
    build.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="app-store-", dir=build) as staging:
        destination = Path(staging)
        renderer = MEDIA / "Artwork Source" / "RenderPlacements.swift"
        subprocess.run(["swift", renderer, "--all", destination], check=True)
        videos = destination / "App Previews and Screenshots" / "App Previews"
        videos.mkdir(parents=True)
        render_preview(videos, "01-iPhone-Dynamic-Island-Large", 886, 1920)
        render_preview(videos, "05-iPhone-Home-Button-Medium", 750, 1334)

        exports = [path for path in destination.rglob("*") if path.is_file()]
        for path in exports:
            target = MEDIA / path.relative_to(destination)
            target.parent.mkdir(parents=True, exist_ok=True)
            path.replace(target)
        print(f"Generated {len(exports)} files in {MEDIA}")


if __name__ == "__main__":
    main()
