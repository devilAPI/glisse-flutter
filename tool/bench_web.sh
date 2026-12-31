#!/usr/bin/env bash
# Benchmark the web build in Chromium: same fixed-work scroll as tool/bench.sh,
# driven through chromedriver.
#
#   ./tool/bench_web.sh [EXP value] [label]
set -uo pipefail

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$TOOL_DIR")"
if [ -n "${FLUTTER_BIN:-}" ]; then export PATH="$FLUTTER_BIN:$PATH"; fi

EXP_VALUE="${1:-none}"
LABEL="${2:-web}"
PORT="${CHROMEDRIVER_PORT:-4444}"

export CHROME_EXECUTABLE="${CHROME_EXECUTABLE:-/snap/bin/chromium}"
DRIVER="${CHROMEDRIVER:-$HOME/.local/opt/chromedriver}"

if ! curl -s "http://127.0.0.1:$PORT/status" >/dev/null 2>&1; then
  "$DRIVER" --port="$PORT" >/tmp/chromedriver.log 2>&1 &
  for _ in $(seq 1 60); do
    curl -s "http://127.0.0.1:$PORT/status" >/dev/null 2>&1 && break
    sleep 0.2
  done
fi

cd "$REPO_DIR/example" || exit 1

ARGS=()
if [ "$EXP_VALUE" != "none" ]; then
  ARGS+=(--dart-define=EXP="$EXP_VALUE")
fi

flutter drive \
  --driver=test_driver/perf_driver.dart \
  --target=integration_test/bench_test.dart \
  -d web-server --browser-name=chrome --profile "${ARGS[@]}" >"/tmp/web_${LABEL}.log" 2>&1

python3 "$TOOL_DIR/bench_summary.py" "/tmp/web_${LABEL}.log" "$LABEL"
