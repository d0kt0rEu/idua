# xrefresh 1.1.1, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xrefresh-1.1.1.tar.xz"
    cd xrefresh-1.1.1
    docdir="--docdir=$XORG_PREFIX/share/doc/xrefresh-1.1.1"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xrefresh-1.1.1
    make DESTDIR="$pkgdir" install
}
