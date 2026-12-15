#!/bin/bash
set -euo pipefail

FPS="${FPS:-60}"; SCALE="${SCALE:-1}"; WORKERS="${WORKERS:-2}"; OUT_DIR="${OUT_DIR:-out}"
EXPECT=$((TO - FROM))
mkdir -p "$OUT_DIR" tools work

echo "== tools: chrome-headless-shell =="
if [ ! -x tools/chrome-headless-shell-linux64/chrome-headless-shell ]; then
  curl -fsSL -o tools/chs.zip \
    https://storage.googleapis.com/chrome-for-testing-public/131.0.6778.204/linux64/chrome-headless-shell-linux64.zip
  unzip -q -o tools/chs.zip -d tools
fi
export CHROME_PATH="$PWD/tools/chrome-headless-shell-linux64/chrome-headless-shell"
chmod +x "$CHROME_PATH"
node --version; ffmpeg -version | head -1

echo "== download package =="
curl -fsSL -o work/bs.zip "$PACKAGE_URL"
unzip -q -o work/bs.zip -d work
cd work/bs
PROJ="$PWD/$PROJECT"
[ -f "$PROJ/story.json" ] || { echo "No story.json at $PROJ"; exit 1; }
rm -rf "$PROJ/build/frames"

export LIBGL_ALWAYS_SOFTWARE=1
unset BS_ANGLE || true

echo "== WebGL renderer (expect SwiftShader) =="
node scripts/render.mjs eval "$PROJ" --js \
  "(()=>{const c=document.createElement('canvas');const g=c.getContext('webgl2')||c.getContext('webgl');if(!g)return 'NO WEBGL';const e=g.getExtension('WEBGL_debug_renderer_info');return e?g.getParameter(e.UNMASKED_RENDERER_WEBGL):g.getParameter(g.RENDERER)})()" \
  || echo "renderer probe failed (non-fatal)"

echo "== render frames [$FROM, $TO) =="
T0=$(date +%s)
node scripts/render.mjs frames "$PROJ" --workers "$WORKERS" --scale "$SCALE" \
  --fps "$FPS" --from "$FROM" --to "$TO"
T1=$(date +%s)
ELAPSED=$((T1 - T0)); [ "$ELAPSED" -gt 0 ] || ELAPSED=1

N=$(ls "$PROJ/build/frames"/*.jpg 2>/dev/null | wc -l)
echo "frames rendered: $N (expect $EXPECT) in ${ELAPSED}s"
[ "$N" -eq "$EXPECT" ] || { echo "FRAME COUNT MISMATCH"; exit 1; }
FPM=$(python3 -c "print(f'{$N/$ELAPSED*60:.2f}')")
echo "RESULT chunk=$CHUNK frames=$N seconds=$ELAPSED frames_per_min=$FPM"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  echo "| $CHUNK | [$FROM,$TO) | $N | ${ELAPSED}s | $FPM |" >> "$GITHUB_STEP_SUMMARY"
fi

echo "== encode segment MP4 =="
SEG="$OLDPWD/$OUT_DIR/segment-$(printf %02d "$CHUNK").mp4"
ffmpeg -y -v error -framerate "$FPS" -start_number "$FROM" \
  -i "$PROJ/build/frames/%05d.jpg" -frames:v "$EXPECT" \
  -c:v libx264 -pix_fmt yuv420p -r "$FPS" -crf 14 -preset medium \
  -movflags +faststart "$SEG"

GOT=$(ffprobe -v error -count_frames -select_streams v:0 \
  -show_entries stream=nb_read_frames -of default=noprint_wrappers=1:nokey=1 "$SEG")
echo "segment frames: $GOT (expect $EXPECT)"
[ "$GOT" -eq "$EXPECT" ] || { echo "SEGMENT FRAME COUNT MISMATCH"; exit 1; }
ls -la "$SEG"
echo "DONE chunk $CHUNK"
