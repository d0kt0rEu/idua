# libxpm 3.5.19, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXpm-3.5.19.tar.xz"
    cd libXpm-3.5.19
    docdir="--docdir=$XORG_PREFIX/share/doc/libXpm-3.5.19"
    ./configure $XORG_CONFIG $docdir --disable-open-zfile
    make
}

package() {
    cd libXpm-3.5.19
    make DESTDIR="$pkgdir" install
}
