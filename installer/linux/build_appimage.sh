#!/usr/bin/env bash
# Packt das gebaute Linux-Bundle samt libmpv in ein AppImage unter dist/.
# Aufruf aus dem Projektordner: bash installer/linux/build_appimage.sh 1.0.0 [x86_64|aarch64]
set -euo pipefail

version="${1:?Version fehlt, zum Beispiel 1.0.0}"
arch="${2:-x86_64}"
work="build/appimage"
appdir="$work/AppDir"
linuxdeploy="$work/linuxdeploy.AppImage"

# Flutter nennt die 64-Bit-ARM-Architektur "arm64", die AppImage-Welt "aarch64".
case "$arch" in
  x86_64)
    bundle="build/linux/x64/release/bundle"
    name="x86_64"
    mpv_arch="x86-64"
    sha256="c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d"
    ;;
  aarch64)
    bundle="build/linux/arm64/release/bundle"
    name="arm64"
    mpv_arch="AArch64"
    sha256="620095110d693282b8ebeb244a95b5e911cf8f65f76c88b4b47d16ae6346fcff"
    ;;
  *)
    echo "Unbekannte Architektur: $arch (x86_64 oder aarch64)" >&2
    exit 1
    ;;
esac

rm -rf "$work"
mkdir -p "$appdir/usr/bin" dist

curl -fsSL --retry 3 -o "$linuxdeploy" \
  "https://github.com/linuxdeploy/linuxdeploy/releases/download/1-alpha-20251107-1/linuxdeploy-$arch.AppImage"
echo "$sha256  $linuxdeploy" | sha256sum --check
chmod +x "$linuxdeploy"

cp -r "$bundle/." "$appdir/usr/bin/"
cp assets/branding/icon_256.png "$work/denns-iptv.png"

libmpv="$(ldconfig -p | awk -v a="$mpv_arch" '$0 ~ "libmpv\\.so\\.2 .*" a {print $NF; exit}')"
[[ -n "$libmpv" ]] || { echo "libmpv.so.2 für $arch nicht gefunden (Paket libmpv-dev)" >&2; exit 1; }

# GitHub-Runner haben kein FUSE, deshalb wird linuxdeploy zum Ausführen entpackt.
export APPIMAGE_EXTRACT_AND_RUN=1
export LINUXDEPLOY_OUTPUT_VERSION="$version"
export LDAI_OUTPUT="dist/denns-iptv-$version-linux-$name.AppImage"
"$linuxdeploy" --appdir "$appdir" \
  --library "$libmpv" \
  --desktop-file installer/linux/denns-iptv.desktop \
  --icon-file "$work/denns-iptv.png" \
  --custom-apprun installer/linux/AppRun \
  --output appimage

test -s "$LDAI_OUTPUT"
