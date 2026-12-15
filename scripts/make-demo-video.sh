#!/usr/bin/env bash
# Turns the output of scripts/client-steps-demo.sh into the README media:
#   docs/media/foundry.webp  the whole flyover as an animated WebP (plays inline on GitHub and in browsers)
#   docs/media/foundry-*.png the hero shots
# Usage: scripts/make-demo-video.sh <shots folder> [width, default 720] [quality, default 62]
# Needs Pillow with WebP (python3 -c "from PIL import features; print(features.check('webp_anim'))") and ImageMagick.
# The flyover frames are named by the millisecond they were grabbed; each frame keeps its real duration, so the
# animation plays in real time however fast the capture ran.
set -euo pipefail
cd "$(dirname "$0")/.."
SHOTS=$(cd "$1" && pwd)
OUT=docs/media
for f in "$SHOTS"/foundry-*.png; do
  convert "$f" -crop 854x480+85+80 +repage -strip "$OUT/$(basename "$f")"
done
python3 -I - "$SHOTS/flyover" "$OUT/foundry.webp" "${2:-720}" "${3:-62}" <<'PY'
import os, sys
from PIL import Image
d, out, width, quality = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
fs = sorted(f for f in os.listdir(d) if f.endswith(".ppm"))
ts = [int(f[:-4]) for f in fs]
frames, durations = [], []
for i, f in enumerate(fs):
    im = Image.open(os.path.join(d, f)).convert("RGB")
    if im.width != width: im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
    frames.append(im)
    durations.append(ts[i + 1] - ts[i] if i + 1 < len(fs) else 1500)
frames[0].save(out, save_all=True, append_images=frames[1:], duration=durations, loop=0,
               quality=quality, method=4, minimize_size=False)
print("%s: %d frames, %.1f s, %.1f MB" % (out, len(frames), sum(durations) / 1000, os.path.getsize(out) / 1e6))
PY
