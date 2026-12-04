# libxext 1.3.7, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXext-1.3.7.tar.xz"
    cd libXext-1.3.7
    docdir="--docdir=$XORG_PREFIX/share/doc/libXext-1.3.7"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXext-1.3.7
    make DESTDIR="$pkgdir" install
}
