# libtasn1, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/libtasn1-$pkgver.tar.gz"
    cd "libtasn1-$pkgver" || return
    ./configure --prefix=/usr --disable-static
    make
}

package() {
    cd "libtasn1-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
