# encodings 1.1.0, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/encodings-1.1.0.tar.xz"
    cd encodings-1.1.0
    docdir="--docdir=$XORG_PREFIX/share/doc/encodings-1.1.0"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd encodings-1.1.0
    make DESTDIR="$pkgdir" install
}
