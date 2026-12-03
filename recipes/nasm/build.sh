# nasm, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/nasm-$pkgver.tar.xz"
    cd "nasm-$pkgver" || return
    ./configure --prefix=/usr
    make
}

package() {
    cd "nasm-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
