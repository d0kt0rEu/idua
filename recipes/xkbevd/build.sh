# xkbevd 1.1.6, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xkbevd-1.1.6.tar.xz"
    cd xkbevd-1.1.6
    docdir="--docdir=$XORG_PREFIX/share/doc/xkbevd-1.1.6"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xkbevd-1.1.6
    make DESTDIR="$pkgdir" install
}
