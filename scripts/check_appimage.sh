#!/usr/bin/env bash
# Starts an AppImage under a virtual display and checks that WebKit's helper
# processes come up, which only happens when the rewritten helper path and the
# bundled libraries work. Needs xvfb, dbus-x11, procps and a GL driver.
set -euo pipefail

appimage="${1:?Usage: check_appimage.sh path/to/App.AppImage}"
[ -x "$appimage" ] || { echo "Not executable: $appimage" >&2; exit 66; }

# FUSE is usually missing where this runs.
export APPIMAGE_EXTRACT_AND_RUN=1
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
export LOG="$log"

xvfb-run -a dbus-run-session -- bash -c '
  "$0" > "$LOG" 2>&1 &
  app=$!
  ready=""
  for _ in $(seq 1 90); do
    # The [X] spelling keeps these patterns from matching this shell itself.
    if pgrep -f "[W]ebKitWebProcess" >/dev/null && pgrep -f "[W]ebKitNetworkProcess" >/dev/null; then
      ready=1
      break
    fi
    kill -0 "$app" 2>/dev/null || break
    sleep 1
  done
  pkill -f "[W]ebKitWebProcess" || true
  kill "$app" 2>/dev/null || true
  wait "$app" 2>/dev/null || true
  [ -n "$ready" ]
' "$appimage" || {
  echo "The AppImage did not start WebKit's helper processes:" >&2
  tail -n 40 "$log" >&2
  exit 1
}
echo "AppImage started and WebKit's helper processes are running."
