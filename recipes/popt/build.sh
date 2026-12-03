# popt, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/popt-$pkgver.tar.gz"
    cd "popt-$pkgver" || return
    ./configure --prefix=/usr --disable-static
    make
}

package() {
    cd "popt-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
