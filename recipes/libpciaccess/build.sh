# libpciaccess 0.19, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libpciaccess-0.19.tar.xz"
    cd libpciaccess-0.19
    docdir="--docdir=$XORG_PREFIX/share/doc/libpciaccess-0.19"
    meson setup --prefix=$XORG_PREFIX --buildtype=release build
    ninja -C build
}

package() {
    cd libpciaccess-0.19
    DESTDIR="$pkgdir" ninja -C build install
}
