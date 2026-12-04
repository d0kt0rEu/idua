# libxrender 0.9.12, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXrender-0.9.12.tar.xz"
    cd libXrender-0.9.12
    docdir="--docdir=$XORG_PREFIX/share/doc/libXrender-0.9.12"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXrender-0.9.12
    make DESTDIR="$pkgdir" install
}
