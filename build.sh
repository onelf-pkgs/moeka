#!/bin/sh
# Builds Moeka for this machine's architecture into dist/:
#
#   moeka-<arch>.onelf
#
# Upstream's Linux archive carries the XCB/XKB libraries, the icon and
# the license texts, and the recipe assembles them into one tree. The
# binary is built here from the archive's own commit, because upstream's
# needs patches/ for PDF and PNG export to work. Wayland, Vulkan, fontconfig and
# WebKitGTK for export are dlopen'd: the first three stay the host's
# and the shared webkit set carries the last. GL and Vulkan drivers
# come from the pinned gl-vulkan build at launch on hosts without a
# usable stack. The bundle updates itself from the latest release,
# accepting only updates signed with update.pub when the repository has
# one, and unsigned ones until then.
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

# The WebKitGTK set the entrypoints select at launch for
# PDF and PNG export, fetched and verified like the GL build.
webkit_set_version=$(toml sets.webkit version)
webkit_set_url=$(toml sets.webkit url | sed "s/{version}/$webkit_set_version/; s/{arch}/$arch/")
webkit_set_blake3=$(toml sets.webkit.blake3 "$arch")
if [ -z "$webkit_set_blake3" ]; then
    echo "the webkit set for $arch is not pinned yet; fill [sets.webkit.blake3] from webkit v$webkit_set_version" >&2
    exit 1
fi

xbps-install -Syu xbps > /dev/null
xbps-install -Syu > /dev/null
xbps-install -y curl unzip xkeyboard-config tar zstd patchelf \
    shared-mime-info python3 git patch rust cargo clang cmake pkg-config \
    fontconfig-devel openssl-devel alsa-lib-devel wayland-devel \
    libxcb-devel libxkbcommon-devel libxkbcommon-x11 > /dev/null

# lavapipe and the minimal LLVM it links, from the Mesa repository's
# lvp tarball: the software Vulkan fallback for hosts with no GPU
# stack at all.
lvp_source="sources.lvp-$arch"
lvp_version=$(toml "$lvp_source" version)
lvp_url=$(toml "$lvp_source" url | sed "s/{version}/$lvp_version/")
lvp_file="build/src/lvp-$arch.tar.zst"
if [ ! -f "$lvp_file" ]; then
    mkdir -p build/src
    curl -fL --retry 3 -o "$lvp_file.part" "$lvp_url"
    mv "$lvp_file.part" "$lvp_file"
fi
echo "$(toml "$lvp_source" sha256)  $lvp_file" | sha256sum -c - > /dev/null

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

root=$PWD
work=$root/build/work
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
# through an $ORIGIN/lib RUNPATH, and the license texts
# and icon ship beside it. The install/uninstall scripts go: onelf's
# integrate does that job.
mv "$pkg/lib" "$pkg/LICENSE" "$pkg/THIRD_PARTY_NOTICES.md" \
    "$pkg/README.txt" "$pkg/licenses" "$tree/"

# Upstream's optimized build never sees the export page load, which the
# patch fixes. When it stops applying, check whether the archive's own
# binary can be used again. The servers for SSH workspaces come out of
# that binary, and their manifest names the commit to build.
commit=$(python3 -I - "$pkg/Moeka" "$work/servers.mrb" <<'EOF'
import json, sys
data = open(sys.argv[1], "rb").read()
start = data.index(b'{"build":{"server_version"') - 12
body = start + 12 + int.from_bytes(data[start + 8:start + 12], "little")
manifest = json.loads(data[start + 12:body])
end = body + sum(p["compressed_bytes"] for p in manifest["payloads"])
open(sys.argv[2], "wb").write(data[start:end])
print(manifest["build"]["source_sha"])
EOF
)
src=$work/src
git -c advice.detachedHead=false clone -q --depth 1 --branch "v$version" \
    https://github.com/MoekaProject/moeka "$src"
[ "$(git -C "$src" rev-parse HEAD)" = "$commit" ] || {
    echo "tag v$version is not the commit upstream's binary was built from" >&2
    exit 1
}
patch -d "$src" -p1 < patches/export-state.patch
(
    cd "$src"
    MOEKA_REMOTE_BUNDLE=$work/servers.mrb MOEKA_REQUIRE_REMOTE_BUNDLE=1 \
        CARGO_TARGET_DIR=$root/build/target CARGO_INCREMENTAL=0 \
        cargo build --release --locked
)
cp build/target/release/moeka "$tree/Moeka"
patchelf --set-rpath '$ORIGIN/lib' "$tree/Moeka"

# WebKitGTK takes a local page's type from the MIME database, and a host
# without one would have the export render the page's source.
mkdir -p "$tree/share/mime"
cp /usr/share/mime/mime.cache "$tree/share/mime/"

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

# lavapipe and the minimal LLVM it links become the software Vulkan
# fallback. Its libraries join lib/, where the bundle's library search
# path already looks; its ICD manifest goes outside share/vulkan/icd.d
# on purpose: there onelf-rt would treat it as a packaged driver and
# reorder the host's ICDs, while [env] names it through
# VK_ADD_DRIVER_FILES, which the loader appends last.
lvp_dir=$work/lvp
mkdir -p "$lvp_dir"
tar --zstd -xf "$lvp_file" -C "$lvp_dir"
cp -a "$lvp_dir/lib/." "$tree/lib/"
# Moeka draws only with Vulkan but opens its loader by name, which the
# launch cannot see: a host with libGL and no libvulkan would pass for
# a usable stack and the pinned GL build would not be fetched. The
# driver names the loader for every entrypoint instead. Nothing but
# the loader opens the driver, so it is always loaded by then.
patchelf --add-needed libvulkan.so.1 "$tree/lib/libvulkan_lvp.so"
mkdir -p "$tree/share/vulkan-lvp"
cp "$lvp_dir/share/vulkan/icd.d/lvp_icd.json" "$tree/share/vulkan-lvp/lvp_icd.json"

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
export WEBKIT_SET_URL=$webkit_set_url
export WEBKIT_SET_BLAKE3=$webkit_set_blake3
cp onelf.toml "$tree/onelf.toml"
cp webkit.toml "$tree/webkit.toml"
cat >> "$tree/onelf.toml" <<EOF

[update]
url = "https://github.com/onelf-pkgs/moeka/releases/latest/download/moeka-$arch.onelf"
revision = $revision
$trust
EOF

mkdir -p dist
onelf build "$tree" -o "dist/moeka-$arch.onelf"

ls -l dist
