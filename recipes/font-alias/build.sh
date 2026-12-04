# font-alias 1.0.6, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/font-alias-1.0.6.tar.xz"
    cd font-alias-1.0.6
    docdir="--docdir=$XORG_PREFIX/share/doc/font-alias-1.0.6"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd font-alias-1.0.6
    make DESTDIR="$pkgdir" install
}
