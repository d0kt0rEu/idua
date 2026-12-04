# xev 1.2.7, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xev-1.2.7.tar.xz"
    cd xev-1.2.7
    docdir="--docdir=$XORG_PREFIX/share/doc/xev-1.2.7"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xev-1.2.7
    make DESTDIR="$pkgdir" install
}
