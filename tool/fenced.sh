#!/usr/bin/env bash
# Runs a command inside a memory-fenced systemd scope and reports its peak
# cgroup memory and wall time. Never run the Flutter suite without it: a tester
# that grows past the limit is killed inside the scope, not by the kernel
# picking a victim on the desktop.
#
#   tool/fenced.sh flutter test [args...]
set -uo pipefail
LIMIT="${FENCE_LIMIT:-8G}"
cmd=("$@")
if [[ ${#cmd[@]} -eq 0 ]]; then
  echo "usage: tool/fenced.sh <command...>" >&2
  exit 64
fi
quoted=$(printf '%q ' "${cmd[@]}")
start=$(date +%s)
systemd-run --user --scope -q -p "MemoryMax=$LIMIT" -p MemorySwapMax=0 -- bash -c "
  $quoted
  rc=\$?
  cg=/sys/fs/cgroup\$(cut -d: -f3 /proc/self/cgroup)
  peak=\$(cat \"\$cg/memory.peak\" 2>/dev/null)
  current=\$(cat \"\$cg/memory.current\" 2>/dev/null)
  echo \"__FENCE__ peak=\${peak:-?} bytes last=\${current:-?} bytes limit=$LIMIT\"
  exit \$rc
"
rc=$?
end=$(date +%s)
echo "__FENCE__ wall=$((end - start))s exit=$rc" >&2
exit $rc
