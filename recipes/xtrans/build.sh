# xtrans 1.6.0, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xtrans-1.6.0.tar.xz"
    cd xtrans-1.6.0
    docdir="--docdir=$XORG_PREFIX/share/doc/xtrans-1.6.0"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xtrans-1.6.0
    make DESTDIR="$pkgdir" install
}
