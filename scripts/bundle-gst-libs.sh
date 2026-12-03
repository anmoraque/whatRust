#!/bin/sh
# Bundle the GStreamer plugins that match the GStreamer core the AppImage
# already ships, and repack the AppImage in place.
#
#   scripts/bundle-gst-libs.sh path/to/whatRust_x.y.z_amd64.AppImage
#
# Why: linuxdeploy bundles WebKitGTK and its GStreamer *core* libraries from
# the Ubuntu build host (1.20.x), but not the plugins. On a distro whose
# GStreamer plugins are newer (Arch ships 1.28) the 1.20 core refuses to load
# them, so WebKit gets no playbin/oggdemux/opusdec at all. Playing a voice
# message then aborts the web process (SIGABRT, coredump) and the window
# freezes. Shipping the 1.20 plugins next to the 1.20 core fixes it and keeps
# the AppImage self-contained.
#
# usr/lib/gstreamer-1.0 is the first entry AppRun.wrapped puts in
# GST_PLUGIN_SYSTEM_PATH_1_0, so no env override is needed for the plugins.
# A small AppRun hook sets GST_PLUGIN_SCANNER (the bundled one) and a private
# registry, because the system's registry would be rewritten by both versions
# on every start.
#
# Needs: appimagetool on PATH (or $APPIMAGETOOL). Set APPIMAGE_EXTRACT_AND_RUN=1
# where FUSE is unavailable (CI runners).
#
# Overridable for testing:
#   GST_PLUGIN_SRC       dir with the matching plugins (default: Debian multiarch)
#   GST_SCANNER          gst-plugin-scanner binary to bundle
#   GST_EXTRA_LIB_DIR    dir holding libgstrtp/rtsp/sdp/net and libFLAC.so.8
set -eu

img=${1:?usage: $0 path/to/app.AppImage}
img=$(cd "$(dirname "$img")" && pwd)/$(basename "$img")
tool=${APPIMAGETOOL:-appimagetool}
plugin_src=${GST_PLUGIN_SRC:-/usr/lib/x86_64-linux-gnu/gstreamer-1.0}
scanner=${GST_SCANNER:-/usr/lib/x86_64-linux-gnu/gstreamer1.0/gstreamer-1.0/gst-plugin-scanner}
extra_lib_dir=${GST_EXTRA_LIB_DIR:-/usr/lib/x86_64-linux-gnu}
hook=whatrust-gst-1.20.sh

[ -d "$plugin_src" ] || { echo "bundle-gst-libs: no plugins in $plugin_src" >&2; exit 1; }
[ -x "$scanner" ] || { echo "bundle-gst-libs: no scanner at $scanner" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cd "$work"
"$img" --appimage-extract >/dev/null

plugins=squashfs-root/usr/lib/gstreamer-1.0
mkdir -p "$plugins"
cp -a "$plugin_src"/*.so "$plugins"/
cp "$scanner" "$plugins/gst-plugin-scanner"
chmod 755 "$plugins/gst-plugin-scanner"

# Plugins whose dependencies are not part of the bundle and not worth pulling
# in: visualisations, taglib, camerabin (needs gst-plugins-bad's camera
# helpers), and theora/vpx (no libtheoradec/libvpx in the bundle; WhatsApp
# sends H.264/MP4). They would only warn on every plugin scan.
rm -f "$plugins"/libgstcamerabin.so "$plugins"/libgstlibvisual.so \
      "$plugins"/libgsttaglib.so "$plugins"/libgsttheora.so "$plugins"/libgstvpx.so

# Runtime libraries the bundled 1.20 plugins link against but linuxdeploy did
# not copy (it only follows WebKit's direct dependencies). Without libgstrtp
# the MP4 demuxer fails to load, and FLAC needs libFLAC.so.8 (Ubuntu's soname).
for pat in 'libgstrtp-1.0.so.0*' 'libgstrtsp-1.0.so.0*' 'libgstsdp-1.0.so.0*' \
           'libgstnet-1.0.so.0*' 'libFLAC.so.8*'; do
  for f in "$extra_lib_dir"/$pat; do
    [ -e "$f" ] && cp -a "$f" squashfs-root/usr/lib/
  done
done
[ -e squashfs-root/usr/lib/libgstrtp-1.0.so.0 ] \
  || { echo "bundle-gst-libs: libgstrtp-1.0.so.0 not found in $extra_lib_dir" >&2; exit 1; }

cat > "squashfs-root/apprun-hooks/$hook" <<'HOOK_EOF'
# whatRust: the AppImage ships the GStreamer 1.20 core but no plugins; the
# plugins bundled next to it (usr/lib/gstreamer-1.0) are the matching 1.20
# build. Point the scanner at the bundled copy and keep a private registry so
# the system's GStreamer (newer) doesn't invalidate it on every start.
export GST_PLUGIN_SCANNER="$APPDIR/usr/lib/gstreamer-1.0/gst-plugin-scanner"
export GST_REGISTRY_1_0="${XDG_CACHE_HOME:-$HOME/.cache}/whatrust/gstreamer-1.0-registry.bin"
mkdir -p "$(dirname "$GST_REGISTRY_1_0")" 2>/dev/null || true
HOOK_EOF

if ! grep -q "apprun-hooks/\"$hook\"" squashfs-root/AppRun; then
  sed -i 's|^source "$this_dir"/apprun-hooks/"linuxdeploy-plugin-gtk.sh"$|&\nsource "$this_dir"/apprun-hooks/"'"$hook"'"|' squashfs-root/AppRun
fi
grep -q "apprun-hooks/\"$hook\"" squashfs-root/AppRun \
  || { echo "bundle-gst-libs: AppRun does not source $hook" >&2; exit 1; }

find squashfs-root -type d -exec chmod 755 {} +

ARCH=${ARCH:-$(uname -m)} "$tool" --no-appstream squashfs-root "$work/out.AppImage" >/dev/null
chmod +x "$work/out.AppImage"

# Verify the repacked image before replacing the original.
mkdir verify && cd verify
"$work/out.AppImage" --appimage-extract >/dev/null
[ -x squashfs-root/usr/lib/gstreamer-1.0/gst-plugin-scanner ] \
  || { echo "bundle-gst-libs: repacked image lost the scanner" >&2; exit 1; }
[ -e squashfs-root/usr/lib/gstreamer-1.0/libgstopus.so ] \
  || { echo "bundle-gst-libs: repacked image has no opus plugin" >&2; exit 1; }
grep -q "apprun-hooks/\"$hook\"" squashfs-root/AppRun \
  || { echo "bundle-gst-libs: repacked AppRun does not source the hook" >&2; exit 1; }
cd "$work"
mv -f "$work/out.AppImage" "$img"
echo "bundle-gst-libs: bundled $(basename "$plugin_src") plugins into $(basename "$img")"
