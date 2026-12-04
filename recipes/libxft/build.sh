# libxft 2.3.9, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXft-2.3.9.tar.xz"
    cd libXft-2.3.9
    docdir="--docdir=$XORG_PREFIX/share/doc/libXft-2.3.9"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXft-2.3.9
    make DESTDIR="$pkgdir" install
}
