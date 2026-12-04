# font-misc-ethiopic 1.0.5, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/font-misc-ethiopic-1.0.5.tar.xz"
    cd font-misc-ethiopic-1.0.5
    docdir="--docdir=$XORG_PREFIX/share/doc/font-misc-ethiopic-1.0.5"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd font-misc-ethiopic-1.0.5
    make DESTDIR="$pkgdir" install
}
