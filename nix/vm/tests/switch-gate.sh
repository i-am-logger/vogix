#!/usr/bin/env bash
set -uo pipefail
# switch-gate.sh: the lock gate for an ads-dev1 switch (decisions/0245, TC4). Read-only: `vogix desktop lock status`
# as the session user (qs ipc to the shell; no dispatcher, no hyprctl). Passes ONLY on the exact output `unlocked`;
# holds on anything else (secure, locked, "unlocked (no shell instance)", timeout, non-zero exit, empty).
# Refuses until the VM proof (0245: holds after lock, passes after unlock, holds locked with the shell stopped) is
# recorded in switch-gate.proof as the desktop-hyprland log path and sha.
P=/home/logger/Code/logger/.build/myoslabs-release/switch-gate.proof
[ -s "$P" ] || {
  echo "GATE: FAIL: no VM proof recorded yet ($P); 0245 requires it before this gate counts"
  exit 1
}
out=$(timeout 10 vogix desktop lock status 2>&1)
rc=$?
echo "+ $(date -u +%FT%TZ) vogix desktop lock status -> rc=$rc output='$out'"
if [ "$rc" -eq 0 ] && [ "$out" = "unlocked" ]; then
  echo "GATE: PASS (unlocked)"
  exit 0
fi
echo "GATE: FAIL (hold): not exactly 'unlocked'"
exit 1
