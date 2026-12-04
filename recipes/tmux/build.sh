# tmux 3.8
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/tmux-$pkgver.tar.gz"
    cd "tmux-$pkgver"
    ./configure --prefix=/usr
    make
}
package() {
    cd "tmux-$pkgver"
    make DESTDIR="$pkgdir" install
}
