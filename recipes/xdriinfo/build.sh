# xdriinfo 1.0.8, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xdriinfo-1.0.8.tar.xz"
    cd xdriinfo-1.0.8
    docdir="--docdir=$XORG_PREFIX/share/doc/xdriinfo-1.0.8"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xdriinfo-1.0.8
    make DESTDIR="$pkgdir" install
}
