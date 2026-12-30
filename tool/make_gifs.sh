#!/bin/bash
# Convert captured PNG frames into optimized GIFs for the README.
# Run from the package root after `flutter test test/gif_capture.dart`.
#
# Requirements: ffmpeg
set -euo pipefail

for name in button_press switch_toggle slider_drag tab_switch magnifier_move; do
  input="gif_frames/$name/%03d.png"
  output="doc/$name.gif"
  if [ ! -d "gif_frames/$name" ]; then
    echo "Skipping $name: no frames found"
    continue
  fi
  echo "Converting $name -> $output"
  ffmpeg -y -hide_banner -loglevel error -i "$input" \
    -vf "fps=20,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" \
    "$output"
done

echo "Done. GIFs in doc/"
