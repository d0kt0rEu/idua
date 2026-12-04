# xprop 1.2.8, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xprop-1.2.8.tar.xz"
    cd xprop-1.2.8
    docdir="--docdir=$XORG_PREFIX/share/doc/xprop-1.2.8"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xprop-1.2.8
    make DESTDIR="$pkgdir" install
}
