#!/usr/bin/env bash
# Packt build/linux/x64/release/bundle samt libmpv in ein AppImage unter dist/.
# Aufruf aus dem Projektordner: bash installer/linux/build_appimage.sh 1.0.0
set -euo pipefail

version="${1:?Version fehlt, zum Beispiel 1.0.0}"
work="build/appimage"
appdir="$work/AppDir"
linuxdeploy="$work/linuxdeploy.AppImage"

rm -rf "$work"
mkdir -p "$appdir/usr/bin" dist

curl -fsSL --retry 3 -o "$linuxdeploy" \
  "https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-x86_64.AppImage"
echo "c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d  $linuxdeploy" | sha256sum --check
chmod +x "$linuxdeploy"

cp -r build/linux/x64/release/bundle/. "$appdir/usr/bin/"
install -Dm644 LICENSE "$appdir/usr/share/licenses/denns-iptv/LICENSE"
cp assets/branding/icon_256.png "$work/denns-iptv.png"

libmpv="$(ldconfig -p | awk '/libmpv\.so\.2 .*x86-64/ {print $NF; exit}')"
[[ -n "$libmpv" ]] || { echo "libmpv.so.2 nicht gefunden (Paket libmpv-dev)" >&2; exit 1; }

# GitHub-Runner haben kein FUSE, deshalb wird linuxdeploy zum Ausführen entpackt.
export APPIMAGE_EXTRACT_AND_RUN=1
export LINUXDEPLOY_OUTPUT_VERSION="$version"
export LDAI_OUTPUT="dist/denns-iptv-$version-linux-x86_64.AppImage"
"$linuxdeploy" --appdir "$appdir" \
  --library "$libmpv" \
  --desktop-file installer/linux/denns-iptv.desktop \
  --icon-file "$work/denns-iptv.png" \
  --custom-apprun installer/linux/AppRun \
  --output appimage

test -s "$LDAI_OUTPUT"
