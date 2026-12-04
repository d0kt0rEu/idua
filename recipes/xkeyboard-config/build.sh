# xkeyboard-config 2.48, as in BLFS (page xkeyboard-config)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/xkeyboard-config-2.48.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=$XORG_PREFIX --buildtype=release .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    if [ -d $XORG_PREFIX/share/X11/xkb ]; then
    rm -rf $XORG_PREFIX/share/X11/xkb
    rm -f $XORG_PREFIX/share/man/man7/xkeyboard-config.7
    rm -f $XORG_PREFIX/share/pkgconfig/xkeyboard-config.pc
    fi
    DESTDIR="$pkgdir" ninja install
}
