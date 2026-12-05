#!/bin/bash
# Make pwpm a package of its own, and install it into Idua.
# Run on Arch, as yourself (it asks for sudo where it writes to /mnt/lfs):
#   ~/idua/scripts/pack-pwpm.sh          build, pack, install into /mnt/lfs
#   ~/idua/scripts/publish.sh pwpm       then, to put it in the repo
#
# pwpm is built static (Rust's musl target): one file with no C library to
# match, so it runs on any Idua, whatever glibc it has, and keeps working
# while pwpm -Us is replacing glibc itself. A system package (pwpm -Us).
# The release is 1 for a new version in Cargo.toml; PWPM_RELEASE=2 for a
# rebuild of the same version.
#
# Needs on Arch: sudo pacman -S --needed musl
#   and Rust's musl target:  rustup target add x86_64-unknown-linux-musl  (rustup)
#                       or:  sudo pacman -S rust-musl                     (Arch's rust)
set -euo pipefail
# Install scripts run in chroots with this PATH (pwpm before 0.2.4 passes its
# own on): /usr/sbin, where ldconfig is, isn't in Arch's sudo PATH
export PATH=$PATH:/usr/local/sbin:/usr/sbin   # added at the end: your own tools (rustup's cargo) stay first

here=$(dirname "$(readlink -f "$0")")
LFS=${LFS:-/mnt/lfs}
PKGS=${PKGS:-$LFS/sources/packages}
TARGET=x86_64-unknown-linux-musl
src=$here/../pwpm

[ "$(id -u)" -ne 0 ] || { echo "Run me as yourself: cargo builds as you, and I ask for sudo where needed."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted: sudo $here/mount-lfs.sh"; exit 1; }
command -v musl-gcc >/dev/null || { echo "musl-gcc is missing: sudo pacman -S --needed musl"; exit 1; }
if ! [ -d "$(rustc --print target-libdir --target $TARGET 2>/dev/null)" ]; then
    if command -v rustup >/dev/null; then
        rustup target add $TARGET
    else
        echo "Rust's musl target is missing: sudo pacman -S rust-musl"; exit 1
    fi
fi

ver=$(awk -F'"' '/^version *=/ { print $2; exit }' "$src/Cargo.toml")
rel=${PWPM_RELEASE:-1}
file=pwpm-$ver-$rel-x86_64.pkg.tar.zst

echo "=== building pwpm $ver (static) ==="
# The C parts (zstd, ring's crypto) are compiled with musl's gcc wrapper.
(cd "$src" && CC_x86_64_unknown_linux_musl=musl-gcc cargo build --release --target $TARGET)
bin=$src/target/$TARGET/release/pwpm
file "$bin" | grep -qE 'static(-pie)? linked' || { echo "✗ $bin isn't static:"; file "$bin"; exit 1; }

stage=$(mktemp -d "${TMPDIR:-/tmp}/pwpm-pkg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
install -Dm755 "$bin" "$stage/usr/bin/pwpm"
install -Dm644 "$src/README.md" "$stage/usr/share/doc/pwpm/README.md"
install -Dm644 "$here/../LICENSE" "$stage/usr/share/licenses/pwpm/LICENSE"
mkdir "$stage/.pwpm"
cat > "$stage/.pwpm/pkg.def" << EOF
format = 1

[package]
name    = "pwpm"
version = "$ver"
release = $rel
arch    = "x86_64"
system  = true
license = "GPL-3.0-or-later"

[meta]
files = "files.tsv"
EOF

echo "=== packing $file ==="
# Packed by the new pwpm itself, small (--repo): it's meant for downloading.
# The first install takes over the /usr/bin/pwpm chroot-enter.sh copied in
# (--overwrite: no package owned it).
sudo sh -c "cd '$PKGS' && '$bin' -b '$stage/.pwpm/pkg.def' --repo"
over=()
[ -d "$LFS/var/lib/pwpm/local/pwpm" ] || over=(--overwrite)
sudo "$bin" -i "$PKGS/$file" --root "$LFS" "${over[@]}"
echo
echo "pwpm $ver-$rel is a package in Idua now. Publish it with:  $here/publish.sh pwpm"
