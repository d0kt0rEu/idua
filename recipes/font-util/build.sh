# font-util 1.4.2, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/font-util-1.4.2.tar.xz"
    cd font-util-1.4.2
    docdir="--docdir=$XORG_PREFIX/share/doc/font-util-1.4.2"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd font-util-1.4.2
    make DESTDIR="$pkgdir" install
}
