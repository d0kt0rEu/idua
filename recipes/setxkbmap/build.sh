# setxkbmap 1.3.5, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/setxkbmap-1.3.5.tar.xz"
    cd setxkbmap-1.3.5
    docdir="--docdir=$XORG_PREFIX/share/doc/setxkbmap-1.3.5"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd setxkbmap-1.3.5
    make DESTDIR="$pkgdir" install
}
