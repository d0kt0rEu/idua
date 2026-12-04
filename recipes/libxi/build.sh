# libxi 1.8.3, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXi-1.8.3.tar.xz"
    cd libXi-1.8.3
    docdir="--docdir=$XORG_PREFIX/share/doc/libXi-1.8.3"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXi-1.8.3
    make DESTDIR="$pkgdir" install
}
