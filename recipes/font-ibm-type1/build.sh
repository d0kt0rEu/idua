# font-ibm-type1 1.0.4, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/font-ibm-type1-1.0.4.tar.xz"
    cd font-ibm-type1-1.0.4
    docdir="--docdir=$XORG_PREFIX/share/doc/font-ibm-type1-1.0.4"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd font-ibm-type1-1.0.4
    make DESTDIR="$pkgdir" install
}
