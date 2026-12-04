# libxscrnsaver 1.2.5, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXScrnSaver-1.2.5.tar.xz"
    cd libXScrnSaver-1.2.5
    docdir="--docdir=$XORG_PREFIX/share/doc/libXScrnSaver-1.2.5"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXScrnSaver-1.2.5
    make DESTDIR="$pkgdir" install
}
