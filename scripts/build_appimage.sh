#!/usr/bin/env bash
# Builds an AppImage from the Linux release bundle.
#
# Run it on the oldest distribution the AppImage should support (the release
# workflow uses Ubuntu 22.04), after `flutter build linux --release`, with these
# packages installed: libgtk-3-0 libwebkit2gtk-4.1-0 libsecret-1-0
# glib-networking libglib2.0-bin librsvg2-common libgdk-pixbuf2.0-0 libgdk-pixbuf2.0-bin
# ibus-gtk3 fcitx5-frontend-gtk3 gstreamer1.0-plugins-base
# gstreamer1.0-plugins-good python3 file wget patchelf desktop-file-utils squashfs-tools.
set -euo pipefail

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd -- "$repo_root"

linuxdeploy_url="https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-x86_64.AppImage"
linuxdeploy_sha256="c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d"
appimagetool_url="https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage"
appimagetool_sha256="ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0"
runtime_url="https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64"
runtime_sha256="2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d"

pubspec_version="$(awk '/^version:/ { print $2; exit }' pubspec.yaml)"
version="${pubspec_version%%+*}"
release_tag="${RELEASE_TAG:-v${version}}"
if [[ ! "$release_tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "Invalid release tag: $release_tag" >&2
  exit 1
fi

bundle="${BUNDLE_DIR:-build/linux/x64/release/bundle}"
if [ ! -f "$bundle/morebettergakujo_flutter" ]; then
  echo "Linux release bundle not found: $bundle" >&2
  echo "Run flutter build linux --release first." >&2
  exit 66
fi
bundle="$(cd -- "$bundle" && pwd -P)"

output_dir="${OUTPUT_DIR:-dist}"
mkdir -p -- "$output_dir"
output_dir="$(cd -- "$output_dir" && pwd -P)"
appimage_path="$output_dir/MoreBetterGakujo-${release_tag}-linux-x86_64.AppImage"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
tools="$work_dir/tools"
appdir="$work_dir/AppDir"
mkdir -p "$tools"

fetch() { # url sha256 destination
  wget -q -O "$3" "$1"
  echo "$2  $3" | sha256sum -c --status - || {
    echo "Checksum mismatch for $1" >&2
    exit 1
  }
}
fetch "$linuxdeploy_url" "$linuxdeploy_sha256" "$tools/linuxdeploy"
fetch "$appimagetool_url" "$appimagetool_sha256" "$tools/appimagetool"
fetch "$runtime_url" "$runtime_sha256" "$tools/runtime"
chmod +x "$tools/linuxdeploy" "$tools/appimagetool"
# FUSE is often missing in CI and containers, so run the tools extracted.
export APPIMAGE_EXTRACT_AND_RUN=1

lib_dir="/usr/lib/x86_64-linux-gnu"
app_lib="$appdir/usr/lib/morebettergakujo"
mkdir -p "$app_lib" "$appdir/usr/bin" "$appdir/usr/share"
cp -a "$bundle/." "$app_lib/"

# Shared libraries the app and WebKit need; linuxdeploy copies what is not
# part of every system (glibc, libGL and the like stay on the host).
webkit_dir="$lib_dir/webkit2gtk-4.1"
deploy_args=(--appdir "$appdir" --executable "$app_lib/morebettergakujo_flutter")
for helper in WebKitWebProcess WebKitNetworkProcess WebKitGPUProcess; do
  deploy_args+=(--executable "$webkit_dir/$helper")
done
for plugin in "$app_lib"/lib/*.so; do
  deploy_args+=(--library "$plugin")
done
# The Flutter plugins find libflutter_linux_gtk.so through $ORIGIN/lib, which
# linuxdeploy's dependency lookup does not see.
LD_LIBRARY_PATH="$app_lib/lib" "$tools/linuxdeploy" "${deploy_args[@]}"

# WebKit starts its helper processes from a path compiled into libwebkit2gtk
# and ignores WEBKIT_EXEC_PATH in distribution builds. The path is rewritten to
# a relative one of the same length ("/usr" becomes "././"), which resolves
# against the working directory; AppRun changes into AppDir/usr for that.
webkit_rel="lib/x86_64-linux-gnu/webkit2gtk-4.1"
mkdir -p "$appdir/usr/$webkit_rel"
for helper in WebKitWebProcess WebKitNetworkProcess WebKitGPUProcess; do
  cp -a "$webkit_dir/$helper" "$appdir/usr/$webkit_rel/"
done
cp -a "$webkit_dir/injected-bundle" "$appdir/usr/$webkit_rel/"
webkit_lib="$(readlink -f "$appdir/usr/lib/libwebkit2gtk-4.1.so.0")"
LC_ALL=C sed -i "s|/usr/$webkit_rel|././/$webkit_rel|g" "$webkit_lib"
if LC_ALL=C grep -aq "/usr/$webkit_rel" "$webkit_lib"; then
  echo "The WebKit helper path was not rewritten in $webkit_lib" >&2
  exit 1
fi

# HTTPS for libsoup comes from glib-networking as a GIO module.
mkdir -p "$appdir/usr/lib/gio/modules"
cp -a "$lib_dir/gio/modules/libgiognutls.so" "$appdir/usr/lib/gio/modules/"
LD_LIBRARY_PATH="$appdir/usr/lib" "$tools/linuxdeploy" --appdir "$appdir" \
  --library "$appdir/usr/lib/gio/modules/libgiognutls.so"

# GTK must load modules built for this GLib, even on hosts with a different
# multiarch layout. Fcitx 5 supplies both the fcitx and fcitx5 module IDs.
im_src="$lib_dir/gtk-3.0/3.0.0/immodules"
im_dst="$appdir/usr/lib/gtk-3.0/3.0.0/immodules"
mkdir -p "$im_dst"
im_args=()
for module in "$im_src"/*.so; do
  [[ ${module##*/} == im-fcitx.so ]] && continue
  cp -L "$module" "$im_dst/"
  im_args+=(--library "$im_dst/${module##*/}")
done
for module in ibus fcitx5 xim wayland; do
  test -f "$im_dst/im-$module.so" || { echo "Missing GTK module: $module" >&2; exit 1; }
done
"$lib_dir/libgtk-3-0/gtk-query-immodules-3.0" "$im_dst"/*.so |
  sed "s|$appdir|@APPDIR@|g" > "$im_dst/../immodules.cache.in"
LD_LIBRARY_PATH="$appdir/usr/lib" "$tools/linuxdeploy" --appdir "$appdir" "${im_args[@]}"

# Do not scan the host's GStreamer modules with the bundled, older GLib.
# Include playback and conversion for Ogg, Opus, WebM, MP3 and WAV.
gst="$appdir/usr/lib/gstreamer-1.0"
mkdir -p "$gst"
gst_args=()
for plugin in coreelements app playback typefindfunctions autodetect volume \
  audioconvert audioresample audiofx audioparsers audiorate audiomixer \
  videoconvert videoscale videorate videobox videofilter compositor \
  gio pulseaudio ogg vorbis opus matroska vpx wavparse mpg123 id3demux \
  isomp4 subparse encoding wavenc; do
  name="libgst$plugin.so"
  cp "$lib_dir/gstreamer-1.0/$name" "$gst/"
  gst_args+=(--library "$gst/$name")
done
cp "$lib_dir/gstreamer1.0/gstreamer-1.0/gst-plugin-scanner" "$appdir/usr/bin/"
LD_LIBRARY_PATH="$appdir/usr/lib" "$tools/linuxdeploy" --appdir "$appdir" \
  "${gst_args[@]}" --executable "$appdir/usr/bin/gst-plugin-scanner"

# Image loaders GTK uses for icons, and the GSettings schemas it refuses to
# start without.
pixbuf_src="$lib_dir/gdk-pixbuf-2.0/2.10.0"
pixbuf_dst="$appdir/usr/lib/gdk-pixbuf-2.0/2.10.0"
mkdir -p "$pixbuf_dst"
cp -a "$pixbuf_src/loaders" "$pixbuf_dst/"
query_loaders="$lib_dir/gdk-pixbuf-2.0/gdk-pixbuf-query-loaders"
[ -x "$query_loaders" ] || query_loaders="$(command -v gdk-pixbuf-query-loaders)"
# The cache lists absolute paths, so it keeps a placeholder that AppRun fills in.
GDK_PIXBUF_MODULEDIR="$pixbuf_dst/loaders" "$query_loaders" |
  sed "s|$appdir|@APPDIR@|g" > "$pixbuf_dst/loaders.cache.in"
mkdir -p "$appdir/usr/share/glib-2.0/schemas"
cp -a /usr/share/glib-2.0/schemas/. "$appdir/usr/share/glib-2.0/schemas/"
glib-compile-schemas "$appdir/usr/share/glib-2.0/schemas"

python3 scripts/appimage_notices.py "$appdir" "$bundle"

# Bundled libraries are found through RPATH instead of LD_LIBRARY_PATH, which
# would leak into programs the app starts (xdg-open, gio) and break them when
# the host's GLib is newer than the bundled one.
set_rpath() {
  local file="$1" dir rel rpath
  dir="$(dirname "$file")"
  rel="$(realpath --relative-to="$dir" "$appdir/usr/lib")"
  rpath='$ORIGIN'
  [ "$rel" = "." ] || rpath="$rpath/$rel"
  case "$file" in
    "$app_lib"/*) rpath="\$ORIGIN:\$ORIGIN/lib:$rpath" ;;
  esac
  patchelf --force-rpath --set-rpath "$rpath" "$file"
}
while IFS= read -r -d '' file; do
  if [ "$(head -c4 "$file" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ]; then
    set_rpath "$file"
  fi
done < <(find "$appdir/usr" -type f -print0)

cat > "$appdir/AppRun" <<'EOF'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
export GIO_MODULE_DIR="$here/usr/lib/gio/modules"
export GSETTINGS_SCHEMA_DIR="$here/usr/share/glib-2.0/schemas"
export XDG_DATA_DIRS="$here/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

# Modules from the host (NixOS lists its own in GIO_EXTRA_MODULES) are built for
# another GLib and fail to load here. GLib skips a module whose name is already
# taken, so a failed host libgiognutls would also hide the bundled one.
unset GIO_EXTRA_MODULES

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/morebettergakujo"
mkdir -p "$cache_dir" || exit 1
sed "s|@APPDIR@|$here|g" "$here/usr/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache.in" > "$cache_dir/loaders.cache" || exit 1
sed "s|@APPDIR@|$here|g" "$here/usr/lib/gtk-3.0/3.0.0/immodules.cache.in" > "$cache_dir/immodules.cache" || exit 1
export GDK_PIXBUF_MODULE_FILE="$cache_dir/loaders.cache"
export GTK_IM_MODULE_FILE="$cache_dir/immodules.cache"
export GST_PLUGIN_PATH_1_0= GST_PLUGIN_PATH=
export GST_PLUGIN_SYSTEM_PATH_1_0="$here/usr/lib/gstreamer-1.0"
export GST_PLUGIN_SYSTEM_PATH="$GST_PLUGIN_SYSTEM_PATH_1_0"
export GST_PLUGIN_SCANNER_1_0="$here/usr/bin/gst-plugin-scanner"
export GST_PLUGIN_SCANNER="$GST_PLUGIN_SCANNER_1_0"
export GST_REGISTRY_1_0="$cache_dir/registry.bin"
export GST_REGISTRY="$GST_REGISTRY_1_0"

cd "$here/usr" || exit 1
exec "$here/usr/lib/morebettergakujo/morebettergakujo_flutter" "$@"
EOF
chmod 0755 "$appdir/AppRun"

cat > "$appdir/net.yoshida.morebettergakujo.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=More Better Gakujo
Exec=AppRun
Icon=net.yoshida.morebettergakujo
Categories=Education;Network;
StartupWMClass=net.yoshida.morebettergakujo
EOF
install -m 0644 macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png \
  "$appdir/net.yoshida.morebettergakujo.png"
cp "$appdir/net.yoshida.morebettergakujo.png" "$appdir/.DirIcon"
for size in 16 32 64 128 256 512; do
  icon_dir="$appdir/usr/share/icons/hicolor/${size}x${size}/apps"
  mkdir -p "$icon_dir"
  install -m 0644 "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_${size}.png" \
    "$icon_dir/net.yoshida.morebettergakujo.png"
done

ARCH=x86_64 "$tools/appimagetool" --runtime-file "$tools/runtime" \
  --no-appstream "$appdir" "$appimage_path"
chmod 0755 "$appimage_path"
echo "Wrote $appimage_path"
