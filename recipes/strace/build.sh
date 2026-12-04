# strace 7.3
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/strace-$pkgver.tar.xz"
    cd "strace-$pkgver"
    # --enable-mpers=no: no 32-bit personalities (Idua has no multilib)
    ./configure --prefix=/usr --enable-mpers=no
    make
}
package() {
    cd "strace-$pkgver"
    make DESTDIR="$pkgdir" install
}
