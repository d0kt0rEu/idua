# nghttp2, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/nghttp2-$pkgver.tar.xz"
    cd "nghttp2-$pkgver" || return
    ./configure --prefix=/usr     \
                --disable-static  \
                --enable-lib-only \
                --docdir=/usr/share/doc/nghttp2-$pkgver
    make
}

package() {
    cd "nghttp2-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
