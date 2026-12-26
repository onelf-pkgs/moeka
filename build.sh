#!/bin/sh
# Builds Moeka for this machine's architecture into dist/:
#
#   moeka-<arch>.onelf
#
# Nothing is compiled: upstream's Linux archive already carries the
# binary, the XCB/XKB libraries it links against and its icon, and the
# recipe assembles them into one tree. Wayland, Vulkan, fontconfig and
# the optional WebKitGTK export backend are dlopen'd, so they stay the
# host's; GL and Vulkan drivers come from the pinned gl-vulkan build
# at launch on hosts without a usable stack. The bundle updates itself
# from the latest release, accepting only updates signed with
# update.pub when the repository has one, and unsigned ones until then.
#
# Usage: build.sh
#
# Runs as root in a Void Linux (glibc) container with this directory as
# the working directory and onelf on PATH.
set -eu
cd "$(dirname "$0")"

arch=$(uname -m)
case $arch in
x86_64) zip_suffix=x86_64; source=moeka ;;
aarch64) zip_suffix=arm64; source=moeka-linux-arm64 ;;
*)
    echo "unsupported architecture: $arch" >&2
    exit 1
    ;;
esac

# toml <table> <key>: the string value of <key> in [<table>] of
# package.toml.
toml() {
    awk -v table="[$1]" -v key="$2" '
        /^\[/ { in_table = ($0 == table); next }
        in_table && $1 == key && $2 == "=" { gsub(/"/, "", $3); print $3; exit }
    ' package.toml
}

version=$(toml "sources.$source" version)
[ "$(toml sources.moeka version)" = "$version" ] &&
    [ "$(toml sources.moeka-linux-arm64 version)" = "$version" ] || {
    echo "the per-architecture sources must use the same version" >&2
    exit 1
}

gl_version=$(toml gl-build version)
gl_url=$(toml gl-build url | sed "s/{version}/$gl_version/; s/{arch}/$arch/")
gl_blake3=$(toml gl-build.blake3 "$arch")
if [ -z "$gl_blake3" ]; then
    echo "the GL build for $arch is not pinned yet; fill [gl-build.blake3] from mesa v$gl_version" >&2
    exit 1
fi

# The runtime installs only a strictly newer revision, so a client is
# never rolled back: 0.1.43 release 1 is 1001004001. awk reads
# zero-padded parts as decimal.
release=$(sed -n 's/^release = //p' package.toml)
revision=$(echo "$version.$release" | awk -F. '
    NF != 4 { exit 1 }
    { for (i = 2; i <= 4; i++) if ($i >= 1000) exit 1 }
    { printf "%.0f", $1 * 1e9 + $2 * 1e6 + $3 * 1e3 + $4 }
') || {
    echo "version $version release $release does not fit an update revision" >&2
    exit 1
}
if [ -f update.pub ]; then
    trust="key = \"$PWD/update.pub\""
else
    trust="unsigned = true"
fi

xbps-install -Syu xbps > /dev/null
xbps-install -Syu > /dev/null
xbps-install -y curl unzip xkeyboard-config > /dev/null

work=$PWD/build/work
tree=$work/moeka
file=build/src/Moeka-linux-$zip_suffix.zip
if [ ! -f "$file" ]; then
    mkdir -p build/src
    url=$(toml "sources.$source" url | sed "s/{version}/$version/")
    curl -fL --retry 3 -o "$file.part" "$url"
    mv "$file.part" "$file"
fi
echo "$(toml "sources.$source" sha256)  $file" | sha256sum -c - > /dev/null

rm -rf "$work"
mkdir -p "$tree/.onelf/desktop" "$tree/.onelf/icons"
unzip -q "$file" -d "$work"
pkg=$work/Moeka-linux-$zip_suffix

# The archive's own layout carries over: the binary finds its lib/
# through the $ORIGIN/lib RUNPATH upstream set, and the license texts
# and icon ship beside it. The install/uninstall scripts go: onelf's
# integrate does that job.
mv "$pkg/Moeka" "$pkg/lib" "$pkg/LICENSE" "$pkg/THIRD_PARTY_NOTICES.md" \
    "$pkg/README.txt" "$pkg/licenses" "$tree/"
cp desktop/moeka.desktop "$tree/.onelf/desktop/moeka.desktop"
cp "$pkg/app.moeka.moeka.png" "$tree/.onelf/icons/default.png"

# libxkbcommon compiles keymaps from X11 xkb data, which a minimal host
# may lack; the bundle carries it under both names current releases
# look up.
xkb_src=/usr/share/X11/xkb
[ -e "$xkb_src" ] || xkb_src=/usr/share/xkeyboard-config-2
mkdir -p "$tree/share/X11"
cp -rL "$xkb_src" "$tree/share/X11/xkb"
cp -rL "$xkb_src" "$tree/share/xkeyboard-config-2"

# Upstream's "Open with X11 system decorations" launcher, which its
# desktop file offers as an action.
cat > "$tree/moeka-x11" <<'EOF'
#!/bin/sh
MOEKA_FORCE_X11=1 exec "$(dirname "$0")/Moeka" "$@"
EOF
chmod +x "$tree/moeka-x11"

for f in "$tree/Moeka" "$tree/lib/libxcb.so.1" \
    "$tree/lib/libxkbcommon-x11.so.0" "$tree/.onelf/icons/default.png"; do
    [ -e "$f" ] || {
        echo "the tree is missing $f" >&2
        exit 1
    }
done

# The recipe is checked in beside this script; its placeholders expand
# from this environment when onelf loads it. The update section names
# this architecture's asset, so it is added here.
export MOEKA_VERSION=$version
export GL_URL=$gl_url
export GL_BLAKE3=$gl_blake3
cp onelf.toml "$tree/onelf.toml"
cat >> "$tree/onelf.toml" <<EOF

[update]
url = "https://github.com/onelf-pkgs/moeka/releases/latest/download/moeka-$arch.onelf"
revision = $revision
$trust
EOF

mkdir -p dist
onelf build "$tree" -o "dist/moeka-$arch.onelf"

ls -l dist
