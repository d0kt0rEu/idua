# libfontenc 1.1.9, as in BLFS (xorg7-lib)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/libfontenc-1.1.9.tar.xz"
    cd libfontenc-1.1.9
    docdir="--docdir=$XORG_PREFIX/share/doc/libfontenc-1.1.9"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd libfontenc-1.1.9
    make DESTDIR="$pkgdir" install
}
