# libxxf86dga 1.1.7, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXxf86dga-1.1.7.tar.xz"
    cd libXxf86dga-1.1.7
    docdir="--docdir=$XORG_PREFIX/share/doc/libXxf86dga-1.1.7"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXxf86dga-1.1.7
    make DESTDIR="$pkgdir" install
}
