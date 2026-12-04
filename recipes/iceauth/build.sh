# iceauth 1.0.11, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/iceauth-1.0.11.tar.xz"
    cd iceauth-1.0.11
    docdir="--docdir=$XORG_PREFIX/share/doc/iceauth-1.0.11"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd iceauth-1.0.11
    make DESTDIR="$pkgdir" install
}
