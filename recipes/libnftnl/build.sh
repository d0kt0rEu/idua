# libnftnl
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/libnftnl-$pkgver.tar.xz"
    cd "libnftnl-$pkgver" || return
    ./configure --prefix=/usr --disable-static
    make
}

package() {
    cd "libnftnl-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
