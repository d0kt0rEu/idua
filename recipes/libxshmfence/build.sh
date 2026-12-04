# libxshmfence 1.3.3, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libxshmfence-1.3.3.tar.xz"
    cd libxshmfence-1.3.3
    docdir="--docdir=$XORG_PREFIX/share/doc/libxshmfence-1.3.3"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libxshmfence-1.3.3
    make DESTDIR="$pkgdir" install
}
