# libglvnd 1.7.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/libglvnd-v$pkgver.tar.bz2"
    cd "libglvnd-v$pkgver"
    meson setup build --prefix=/usr --buildtype=release -D gles1=false
    ninja -C build
}
package() {
    cd "libglvnd-v$pkgver"
    DESTDIR="$pkgdir" ninja -C build install
}
