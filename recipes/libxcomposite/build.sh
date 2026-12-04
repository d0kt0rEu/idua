# libxcomposite 0.4.7, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXcomposite-0.4.7.tar.xz"
    cd libXcomposite-0.4.7
    docdir="--docdir=$XORG_PREFIX/share/doc/libXcomposite-0.4.7"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXcomposite-0.4.7
    make DESTDIR="$pkgdir" install
}
