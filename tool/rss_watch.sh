#!/usr/bin/env bash
# Runs the suite in a memory-fenced scope while sampling the tester's RSS, so
# growth can be tied to the test that causes it.
#
#   tool/fenced.sh tool/rss_watch.sh flutter test test/pickers_test.dart --concurrency=1
set -uo pipefail
sampler() {
  while :; do
    total=0
    for pid in $(pgrep -f flutter_tester); do
      rss=$(awk '/VmRSS/{print $2}' "/proc/$pid/status" 2>/dev/null)
      total=$((total + ${rss:-0}))
    done
    if [[ $total -gt 0 ]]; then
      printf '%s %s\n' "$(date +%s)" "$total"
    fi
    sleep 2
  done
}
sampler &
watcher=$!
trap 'kill $watcher 2>/dev/null' EXIT
last=0
"$@" 2>&1 | while IFS= read -r line; do
  echo "$line"
done
