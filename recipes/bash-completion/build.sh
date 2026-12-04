# bash-completion 2.18.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/bash-completion-$pkgver.tar.xz"
    cd "bash-completion-$pkgver"
    ./configure --prefix=/usr --sysconfdir=/etc
    make
}
package() {
    cd "bash-completion-$pkgver"
    make DESTDIR="$pkgdir" install
}
