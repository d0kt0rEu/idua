# xpr 1.2.0, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xpr-1.2.0.tar.xz"
    cd xpr-1.2.0
    docdir="--docdir=$XORG_PREFIX/share/doc/xpr-1.2.0"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xpr-1.2.0
    make DESTDIR="$pkgdir" install
}
