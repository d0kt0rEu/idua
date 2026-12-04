# libice 1.1.2, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libICE-1.1.2.tar.xz"
    cd libICE-1.1.2
    docdir="--docdir=$XORG_PREFIX/share/doc/libICE-1.1.2"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libICE-1.1.2
    make DESTDIR="$pkgdir" install
}
