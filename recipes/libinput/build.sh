# libinput 1.31.3, as in BLFS (page libinput)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libinput-1.31.3.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup ..              \
          --prefix=$XORG_PREFIX \
          --buildtype=release   \
          -D debug-gui=false    \
          -D tests=false        \
          -D libwacom=false     \
          -D udev-dir=/usr/lib/udev &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
