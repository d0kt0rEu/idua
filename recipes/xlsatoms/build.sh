# xlsatoms 1.1.5, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xlsatoms-1.1.5.tar.xz"
    cd xlsatoms-1.1.5
    docdir="--docdir=$XORG_PREFIX/share/doc/xlsatoms-1.1.5"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xlsatoms-1.1.5
    make DESTDIR="$pkgdir" install
}
