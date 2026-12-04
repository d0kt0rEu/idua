# xsetroot 1.1.4, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xsetroot-1.1.4.tar.xz"
    cd xsetroot-1.1.4
    docdir="--docdir=$XORG_PREFIX/share/doc/xsetroot-1.1.4"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xsetroot-1.1.4
    make DESTDIR="$pkgdir" install
}
