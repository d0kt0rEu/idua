# fastfetch 2.72.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/fastfetch-$pkgver.tar.gz"
    cd "fastfetch-$pkgver"
    cmake -B build -G Ninja -D CMAKE_BUILD_TYPE=Release -D CMAKE_INSTALL_PREFIX=/usr \
          -D BUILD_TESTS=OFF -D ENABLE_SYSTEM_YYJSON=OFF
    cmake --build build
}
package() {
    cd "fastfetch-$pkgver"
    DESTDIR="$pkgdir" cmake --install build
}
