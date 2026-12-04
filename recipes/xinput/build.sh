# xinput 1.6.4, as in BLFS (xorg7-app)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/xinput-1.6.4.tar.xz"
    cd xinput-1.6.4
    docdir="--docdir=$XORG_PREFIX/share/doc/xinput-1.6.4"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd xinput-1.6.4
    make DESTDIR="$pkgdir" install
}
