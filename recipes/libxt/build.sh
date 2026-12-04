# libxt 1.3.1, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libXt-1.3.1.tar.xz"
    cd libXt-1.3.1
    docdir="--docdir=$XORG_PREFIX/share/doc/libXt-1.3.1"
    ./configure $XORG_CONFIG $docdir \
    --with-appdefaultdir=/etc/X11/app-defaults
    make
}

package() {
    cd libXt-1.3.1
    make DESTDIR="$pkgdir" install
}
