#!/usr/bin/env bash
# Benchmark: run the gallery perf integration test on a fixed virtual display
# and print the frame-timing summary.
#
#   ./tool/bench.sh [EXP value] [label]
#
# Fixed display on purpose: a window that resizes between runs, or a desktop
# with a fractional scale or a tiling compositor, makes raster timings
# incomparable. Xvfb gives a 1280x720 window at device pixel ratio 1 every
# time, with no window manager to resize it, and draws nothing on anyone's
# screen. It renders through Mesa's software GL, so fragment shading costs more
# here than on a real GPU: treat the split between drawing and shading as a
# direction, not a ratio, and cross-check on the web build.
set -uo pipefail

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$TOOL_DIR")"
export PATH="/home/devilapi/src/flutter/bin:$PATH"

EXP_VALUE="${1:-none}"
LABEL="${2:-baseline}"
DISPLAY_NUM="${BENCH_DISPLAY:-:99}"
XVFB="${XVFB_BIN:-$HOME/.local/opt/xvfb/bin/Xvfb}"

if ! xdpyinfo -display "$DISPLAY_NUM" >/dev/null 2>&1; then
  "$XVFB" "$DISPLAY_NUM" -screen 0 1400x900x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
  for _ in $(seq 1 60); do
    xdpyinfo -display "$DISPLAY_NUM" >/dev/null 2>&1 && break
    sleep 0.1
  done
fi

if [ -z "${BENCH_LOCAL:-}" ]; then
  export DISPLAY="$DISPLAY_NUM"
  unset WAYLAND_DISPLAY WAYLAND_SOCKET
  export GDK_BACKEND=x11 GDK_SCALE=1 GDK_DPI_SCALE=1
fi
export GDK_BACKEND=x11 GDK_SCALE=1 GDK_DPI_SCALE=1
export FLUTTER_DRIVER_WAIT_TIMEOUT="${FLUTTER_DRIVER_WAIT_TIMEOUT:-180}"

cd "$REPO_DIR/example" || exit 1

ARGS=()
if [ "$EXP_VALUE" != "none" ]; then
  ARGS+=(--dart-define=EXP="$EXP_VALUE")
fi

# Pinned to the last four cores: the desktop, the browser and this shell run on
# the rest, and llvmpipe's own threads stay on the pinned ones. Contention on a
# shared machine is otherwise the biggest term in the measurement.
CORES="${BENCH_CORES:-8-11}"
REPS="${BENCH_REPS:-1}"

for rep in $(seq 1 "$REPS"); do
  taskset -c "$CORES" flutter drive \
    --driver=test_driver/perf_driver.dart \
    --target=integration_test/${BENCH_TARGET:-bench_test.dart} \
    -d linux --profile "${ARGS[@]}" >"/tmp/bench_${LABEL}_$rep.log" 2>&1
  python3 "$TOOL_DIR/bench_summary.py" "/tmp/bench_${LABEL}_$rep.log" "$LABEL#$rep"
done
python3 "$TOOL_DIR/bench_summary.py" --best "/tmp/bench_${LABEL}_"*.log "$LABEL" 2>/dev/null || true
