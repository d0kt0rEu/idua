# cmake, as in BLFS, with libarchive and libuv bundled
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/cmake-$pkgver.tar.gz"
    cd "cmake-$pkgver" || return
    sed -i '/"lib64"/s/64//' Modules/GNUInstallDirs.cmake
    ./bootstrap --prefix=/usr          \
                --system-libs          \
                --mandir=/share/man    \
                --no-system-jsoncpp    \
                --no-system-cppdap     \
                --no-system-librhash   \
                --no-system-libarchive \
                --no-system-libuv      \
                --docdir="/share/doc/cmake-$pkgver" \
                --parallel="$(nproc)"
    make
}

package() {
    cd "cmake-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
