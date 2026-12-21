#!/usr/bin/env bash
set -eu
here="$(dirname "$(readlink -f "$0")")"

# Preserve unset and empty variables separately. The app restores these only
# for external programs (including the user's browser and mail application).
export MBG_APPIMAGE_CWD="$PWD"
for key in GIO_MODULE_DIR GIO_EXTRA_MODULES GSETTINGS_SCHEMA_DIR XDG_DATA_DIRS \
  GTK_PATH GTK_IM_MODULE_FILE GDK_PIXBUF_MODULE_FILE GST_{PLUGIN_PATH,PLUGIN_SYSTEM_PATH,PLUGIN_SCANNER,REGISTRY}{,_1_0}; do
  if [[ -v $key ]]; then
    export "MBG_HOST_$key=1${!key}"
  else
    export "MBG_HOST_$key=0"
  fi
done

# Different AppImage mounts, even of the same version, use different absolute
# paths. Keep the caches for this invocation until the application exits.
cache_dir=
if [[ "${XDG_RUNTIME_DIR:-}" = /* ]]; then
  cache_dir="$(mktemp -d "$XDG_RUNTIME_DIR/mbg.XXXXXXXX" 2>/dev/null)" || :
fi
if [[ -z "$cache_dir" ]]; then
  parent="${XDG_CACHE_HOME:-$HOME/.cache}/morebettergakujo"
  [[ "$parent" = /* ]] || parent="$PWD/$parent"
  mkdir -p -- "$parent"
  cache_dir="$(mktemp -d "$parent/mbg.XXXXXXXX")"
fi
# Keep the cache until the application has stopped.
trap 'rm -rf -- "$cache_dir"' EXIT

# Escape the quoted GTK path first, then the sed replacement.
replacement="$(printf '%s' "$here" | sed 's/\\/\\\\/g; s/"/\\"/g; s/[\\&|]/\\&/g')"
sed "s|@APPDIR@|$replacement|g" "$here/usr/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache.in" > "$cache_dir/loaders.cache"
sed "s|@APPDIR@|$replacement|g" "$here/usr/lib/gtk-3.0/3.0.0/immodules.cache.in" > "$cache_dir/immodules.cache"
export GDK_PIXBUF_MODULE_FILE="$cache_dir/loaders.cache"
export GTK_IM_MODULE_FILE="$cache_dir/immodules.cache"
export GTK_PATH="$here/usr/lib/gtk-3.0"

export GIO_MODULE_DIR="$here/usr/lib/gio/modules"
export GSETTINGS_SCHEMA_DIR="$here/usr/share/glib-2.0/schemas"
export XDG_DATA_DIRS="$here/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

# Modules from the host (NixOS lists its own in GIO_EXTRA_MODULES) are built for
# another GLib and fail to load here. GLib skips a module whose name is already
# taken, so a failed host libgiognutls would also hide the bundled one.
unset GIO_EXTRA_MODULES

export GST_PLUGIN_PATH_1_0= GST_PLUGIN_PATH=
export GST_PLUGIN_SYSTEM_PATH_1_0="$here/usr/lib/gstreamer-1.0"
export GST_PLUGIN_SYSTEM_PATH="$GST_PLUGIN_SYSTEM_PATH_1_0"
export GST_PLUGIN_SCANNER_1_0="$here/usr/bin/gst-plugin-scanner"
export GST_PLUGIN_SCANNER="$GST_PLUGIN_SCANNER_1_0"
export GST_REGISTRY_1_0="$cache_dir/registry.bin"
export GST_REGISTRY="$GST_REGISTRY_1_0"

cd "$here/usr"
"$here/usr/lib/morebettergakujo/morebettergakujo_flutter" "$@" &
app=$!
trap 'kill -TERM "$app" 2>/dev/null || :; wait "$app" || :; exit 143' HUP INT TERM
wait "$app"
