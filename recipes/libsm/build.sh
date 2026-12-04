# libsm 1.2.6, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libSM-1.2.6.tar.xz"
    cd libSM-1.2.6
    docdir="--docdir=$XORG_PREFIX/share/doc/libSM-1.2.6"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libSM-1.2.6
    make DESTDIR="$pkgdir" install
}
