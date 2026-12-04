# seatd 0.9.3
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/seatd-$pkgver.tar.gz"
    cd "seatd-$pkgver"
    meson setup build --prefix=/usr --buildtype=release \
          -D libseat-logind=systemd -D man-pages=disabled -D examples=disabled
    ninja -C build
}
package() {
    cd "seatd-$pkgver"
    DESTDIR="$pkgdir" ninja -C build install
}
