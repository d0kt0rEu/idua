# xcursorgen 1.0.9, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xcursorgen-1.0.9.tar.xz"
    cd xcursorgen-1.0.9
    docdir="--docdir=$XORG_PREFIX/share/doc/xcursorgen-1.0.9"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xcursorgen-1.0.9
    make DESTDIR="$pkgdir" install
}
