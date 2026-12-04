# conmon 2.2.1: journald logging and seccomp notify are found by pkg-config.
# CFLAGS without upstream's -Werror: a newer gcc's new warnings mustn't stop it.
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/conmon-$pkgver.tar.gz"
    cd "conmon-$pkgver"
    make PREFIX=/usr CFLAGS="-std=c99 -O2 -Wall"
}
package() {
    cd "conmon-$pkgver"
    make PREFIX=/usr DESTDIR="$pkgdir" install.podman
}
