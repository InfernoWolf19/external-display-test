#!/usr/bin/env bash
# Backport27 automated on-device deploy, reload, BootGuard wait, and log/crash pull wrapper.
# Enforces AGENTS.md rules: dpkg scoped strictly to com.infernowolf19.backport27,
# read-only device reads (except /var/jb/tmp/bp27_test.deb and Backport27.* markers),
# never creates Backport27.noguard, and auto-disarms on BootGuard trip.
set -euo pipefail

SSH_HOST="${BP27_SSH_HOST:-}"
SSH_PORT="${BP27_SSH_PORT:-22}"
SSH_USER="${BP27_SSH_USER:-root}"
USERSPACE_REBOOT=0
DRY_RUN=0
WAIT_SECS=55
OUT_DIR="Backport27/device_logs/$(date -u +%Y%m%dT%H%M%SZ)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) SSH_HOST="$2"; shift 2 ;;
    --port) SSH_PORT="$2"; shift 2 ;;
    --user) SSH_USER="$2"; shift 2 ;;
    --userspace-reboot) USERSPACE_REBOOT=1; shift ;;
    --wait) WAIT_SECS="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$SSH_HOST" ]]; then
  echo "Usage: $0 --host <ipad-ip> [--port 22] [--user root] [--userspace-reboot] [--wait 55] [--dry-run]" >&2
  exit 2
fi

DEB="$(ls -t Backport27/packages/com.infernowolf19.backport27_*.deb 2>/dev/null | head -n 1 || true)"
if [[ -z "$DEB" || ! -f "$DEB" ]]; then
  echo "No built .deb found under Backport27/packages/" >&2
  exit 1
fi

# Local .deb safety gate: verify package ID and zero Backport27Core.plist
TMPCHK="$(mktemp -d)"
trap 'rm -rf "$TMPCHK"' EXIT
(cd "$TMPCHK" && ar -x "$OLDPWD/$DEB")
if (cd "$TMPCHK" && tar -tzf data.tar.*) | grep -qi 'Backport27Core\.plist'; then
  echo "ABORT: Backport27Core.plist found in $DEB" >&2
  exit 1
fi
PKG_ID="$(cd "$TMPCHK" && tar -xOzf control.tar.* ./control 2>/dev/null | awk '/^Package:/{print $2}')"
if [[ "$PKG_ID" != "com.infernowolf19.backport27" ]]; then
  echo "ABORT: unexpected package ID '$PKG_ID' in $DEB" >&2
  exit 1
fi

SSH_OPTS=(-p "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)
SCP_OPTS=(-P "$SSH_PORT" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10)

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[DRY-RUN] $*"
  else
    "$@"
  fi
}

echo "==> Local .deb verified: $DEB (Package: $PKG_ID, 0 Backport27Core.plist)"
mkdir -p "$OUT_DIR"

# Backup current multitasking defaults once before installing (read-only snapshot)
run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" \
  'test -f /var/jb/tmp/bp27_defaults_backup.plist || cp /var/mobile/Library/Preferences/com.apple.springboard.plist /var/jb/tmp/bp27_defaults_backup.plist 2>/dev/null || true'

# Verify BootGuard is NOT disabled
run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" \
  'if [ -e /var/jb/tmp/Backport27.noguard ]; then echo "ABORT: Backport27.noguard exists"; exit 1; fi'

# Record pre-deploy timestamp on device so we only pull new .ips files
MARK_TS="0"
if [[ "$DRY_RUN" -eq 0 ]]; then
  MARK_TS="$(ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" 'date +%s')"
fi

# Upload and install strictly com.infernowolf19.backport27
run_cmd scp "${SCP_OPTS[@]}" "$DEB" "${SSH_USER}@${SSH_HOST}:/var/jb/tmp/bp27_test.deb"
run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" \
  'rm -f /var/jb/tmp/Backport27.off.all /var/jb/tmp/Backport27.tripped && dpkg -i /var/jb/tmp/bp27_test.deb && rm -f /var/jb/tmp/bp27_test.deb'

if [[ "$USERSPACE_REBOOT" -eq 1 ]]; then
  echo "==> Triggering userspace-only reboot (for daemon injection: BBD/PTR/AUD)..."
  run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" \
    'rm -f /var/jb/tmp/Backport27.booting && nohup /var/jb/usr/bin/launchctl reboot userspace >/dev/null 2>&1 &' || true
  echo "==> NOTE: After a userspace reboot, enter the iPad passcode if prompted before running UI/unlock tests."
  echo "==> Waiting ${WAIT_SECS}s for userspace reboot + BootGuard window..."
  run_cmd sleep "$WAIT_SECS"
else
  # Note: on Dopamine iPadOS 16.0, sbreload double-launches SpringBoard ~10-11s apart
  # (even with Backport27.off.all), causing BootGuard to false-trip. killall -9 SpringBoard
  # cleanly respawns SpringBoard once under launchd without restarting backboardd.
  echo "==> Reloading SpringBoard (killall -9 SpringBoard)..."
  run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" 'rm -f /var/jb/tmp/Backport27.booting && killall -9 SpringBoard'
  echo "==> Waiting ${WAIT_SECS}s for BootGuard 45s clear window..."
  run_cmd sleep "$WAIT_SECS"
fi

# Pull logs and any new crash reports (read-only)
run_cmd scp "${SCP_OPTS[@]}" "${SSH_USER}@${SSH_HOST}:/var/jb/tmp/Backport27.log" "$OUT_DIR/Backport27.log" || true
run_cmd scp "${SCP_OPTS[@]}" "${SSH_USER}@${SSH_HOST}:/var/jb/tmp/Backport27.tripped" "$OUT_DIR/Backport27.tripped" || true
if [[ "$DRY_RUN" -eq 0 ]]; then
  NEW_IPS="$(ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" \
    "find /var/mobile/Library/Logs/CrashReporter -maxdepth 1 -name '*.ips' -newermt '@${MARK_TS}' 2>/dev/null || true")"
  if [[ -n "$NEW_IPS" ]]; then
    echo "==> New .ips crash report(s) found:"
    echo "$NEW_IPS"
    while IFS= read -r ips; do
      [[ -z "$ips" ]] && continue
      scp "${SCP_OPTS[@]}" "${SSH_USER}@${SSH_HOST}:$ips" "$OUT_DIR/" || true
    done <<< "$NEW_IPS"
  else
    echo "==> Zero new .ips crash reports."
  fi
fi

# Auto-disarm if BootGuard tripped
if [[ -f "$OUT_DIR/Backport27.tripped" ]]; then
  echo "!!! BOOT GUARD TRIPPED — auto-disarming Backport27 (off.all + sbreload) and stopping."
  run_cmd ssh "${SSH_OPTS[@]}" "${SSH_USER}@${SSH_HOST}" 'touch /var/jb/tmp/Backport27.off.all && sbreload'
  exit 3
fi

echo "==> Clean check complete. Logs saved in: $OUT_DIR"
