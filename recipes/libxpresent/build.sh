# libxpresent 1.0.2, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXpresent-1.0.2.tar.xz"
    cd libXpresent-1.0.2
    docdir="--docdir=$XORG_PREFIX/share/doc/libXpresent-1.0.2"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXpresent-1.0.2
    make DESTDIR="$pkgdir" install
}
