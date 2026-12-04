# htop 3.5.3
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/htop-$pkgver.tar.xz"
    cd "htop-$pkgver"
    ./configure --prefix=/usr --sysconfdir=/etc --enable-unicode --enable-capabilities
    make
}
package() {
    cd "htop-$pkgver"
    make DESTDIR="$pkgdir" install
}
