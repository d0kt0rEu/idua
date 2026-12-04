# libxkbfile 1.2.0, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libxkbfile-1.2.0.tar.xz"
    cd libxkbfile-1.2.0
    docdir="--docdir=$XORG_PREFIX/share/doc/libxkbfile-1.2.0"
    meson setup --prefix=$XORG_PREFIX --buildtype=release build
    ninja -C build
}

package() {
    cd libxkbfile-1.2.0
    DESTDIR="$pkgdir" ninja -C build install
}
