# xkbutils 1.0.7, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xkbutils-1.0.7.tar.xz"
    cd xkbutils-1.0.7
    docdir="--docdir=$XORG_PREFIX/share/doc/xkbutils-1.0.7"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xkbutils-1.0.7
    make DESTDIR="$pkgdir" install
}
