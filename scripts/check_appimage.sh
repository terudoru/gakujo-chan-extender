#!/usr/bin/env bash
# Run the actual AppImage without FUSE in a private display and D-Bus session.
# Requires Linux, Python 3, xvfb, dbus-x11 and a GL driver.
set -euo pipefail

appimage="${1:?Usage: check_appimage.sh path/to/App.AppImage}"
[ -x "$appimage" ] || { echo "Not executable: $appimage" >&2; exit 66; }
export APPIMAGE_EXTRACT_AND_RUN=1
exec xvfb-run -a dbus-run-session -- python3 "$(dirname "$0")/check_appimage.py" "$appimage"
