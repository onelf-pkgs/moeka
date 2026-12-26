#!/bin/sh
# Tests the Moeka package build.sh wrote. Runs in the same container,
# right after it.
#
# Usage: test.sh
set -eu
cd "$(dirname "$0")"

arch=$(uname -m)

xbps-install -Syu xbps > /dev/null
xbps-install -Syu > /dev/null
xbps-install -y file > /dev/null

packed=dist/moeka-$arch.onelf
onelf verify "$packed"

# The tree inside the package carries the binary, the libraries it
# links, the keymap data, the licenses and the desktop integration.
paths=$(onelf list "$packed" | awk '{print $NF}')
for path in Moeka moeka-x11 lib/libxcb.so.1 lib/libxkbcommon-x11.so.0 \
    lib/libvulkan_lvp.so lib/libLLVM.so. share/vulkan-lvp/lvp_icd.json \
    share/X11/xkb/rules/evdev LICENSE .onelf/desktop/moeka.desktop \
    .onelf/icons/default.png; do
    case $paths in
    *"$path"*) : ;;
    *)
        echo "the package is missing $path" >&2
        exit 1
        ;;
    esac
done

# The menu entry launches the default entrypoint and the X11 action
# its wrapper; the icon is upstream's.
onelf desktop "$packed" | grep -q '^Exec=moeka %F$'
onelf desktop "$packed" | grep -q '^Exec=moeka-x11 %F$'
onelf icon "$packed" -o /tmp/moeka-icon.png
file /tmp/moeka-icon.png | grep -q 'PNG image data'

extract=$(mktemp -d)
trap 'rm -rf "$extract"' EXIT
onelf extract "$packed" -o "$extract" --file moeka-x11
head -2 "$extract/moeka-x11" | grep -q 'MOEKA_FORCE_X11=1'

echo "moeka-$arch: verify, contents and desktop entry ok"
