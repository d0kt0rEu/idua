# btrfs-progs 7.1, as in BLFS (page btrfs-progs)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/btrfs-progs-v7.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr           \
                --disable-static        \
                --disable-documentation &&
    make
    make fssum
    rm -rf tests/fsck-tests/074-raid56-read
    rm -rf tests/mkfs-tests/010-minimal-size
    rm -rf tests/mkfs-tests/042-rootdir-contents
    rm -rf tests/misc-tests/041-subvolume-delete-during-send
    rm -rf tests/fuzz-tests/010-simple-sb
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
