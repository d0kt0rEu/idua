# libxrandr 1.5.5, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXrandr-1.5.5.tar.xz"
    cd libXrandr-1.5.5
    docdir="--docdir=$XORG_PREFIX/share/doc/libXrandr-1.5.5"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libXrandr-1.5.5
    make DESTDIR="$pkgdir" install
}
