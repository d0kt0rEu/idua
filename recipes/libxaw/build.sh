# libxaw 1.0.16, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXaw-1.0.16.tar.xz"
    cd libXaw-1.0.16
    docdir="--docdir=$XORG_PREFIX/share/doc/libXaw-1.0.16"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXaw-1.0.16
    make DESTDIR="$pkgdir" install
}
