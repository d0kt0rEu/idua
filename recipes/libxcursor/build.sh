# libxcursor 1.2.3, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXcursor-1.2.3.tar.xz"
    cd libXcursor-1.2.3
    docdir="--docdir=$XORG_PREFIX/share/doc/libXcursor-1.2.3"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXcursor-1.2.3
    make DESTDIR="$pkgdir" install
}
