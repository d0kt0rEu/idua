# libxfont2 2.0.9, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXfont2-2.0.9.tar.xz"
    cd libXfont2-2.0.9
    docdir="--docdir=$XORG_PREFIX/share/doc/libXfont2-2.0.9"
    ./configure $XORG_CONFIG $docdir --disable-devel-docs
    make
}

package() {
    cd libXfont2-2.0.9
    make DESTDIR="$pkgdir" install
}
