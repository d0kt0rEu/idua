# xmodmap 1.0.12, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xmodmap-1.0.12.tar.xz"
    cd xmodmap-1.0.12
    docdir="--docdir=$XORG_PREFIX/share/doc/xmodmap-1.0.12"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xmodmap-1.0.12
    make DESTDIR="$pkgdir" install
}
