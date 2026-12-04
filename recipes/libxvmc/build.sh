# libxvmc 1.0.15, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXvMC-1.0.15.tar.xz"
    cd libXvMC-1.0.15
    docdir="--docdir=$XORG_PREFIX/share/doc/libXvMC-1.0.15"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXvMC-1.0.15
    make DESTDIR="$pkgdir" install
}
