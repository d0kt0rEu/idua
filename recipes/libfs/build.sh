# libfs 1.0.10, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libFS-1.0.10.tar.xz"
    cd libFS-1.0.10
    docdir="--docdir=$XORG_PREFIX/share/doc/libFS-1.0.10"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libFS-1.0.10
    make DESTDIR="$pkgdir" install
}
