# xset 1.2.6, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xset-1.2.6.tar.xz"
    cd xset-1.2.6
    docdir="--docdir=$XORG_PREFIX/share/doc/xset-1.2.6"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xset-1.2.6
    make DESTDIR="$pkgdir" install
}
