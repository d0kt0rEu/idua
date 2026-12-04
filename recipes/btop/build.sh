# btop 1.4.8
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/btop-$pkgver.tar.gz"
    cd "btop-$pkgver"
    make PREFIX=/usr
}
package() {
    cd "btop-$pkgver"
    make DESTDIR="$pkgdir" PREFIX=/usr install
}
