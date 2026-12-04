# libx11 1.8.13, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libX11-1.8.13.tar.xz"
    cd libX11-1.8.13
    docdir="--docdir=$XORG_PREFIX/share/doc/libX11-1.8.13"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libX11-1.8.13
    make DESTDIR="$pkgdir" install
}
