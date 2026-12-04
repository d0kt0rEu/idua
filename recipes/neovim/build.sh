# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar xf "$SOURCES/neovim-$pkgver.tar.gz"
    cd "neovim-$pkgver"
    # Point cmake.deps at the checked copies in /sources instead of the
    # network (the chroot has none). CMake checks each against deps.txt's
    # sha256 again before using it.
    local f dep n=0
    for f in "$SOURCES"/nvim-"$pkgver"-*.tar.gz; do
        dep=${f##*/nvim-"$pkgver"-}
        dep=${dep%.tar.gz}
        grep -q "^${dep}_URL " cmake.deps/deps.txt || { echo "deps.txt has no $dep"; return 1; }
        sed -i "s|^${dep}_URL .*|${dep}_URL $f|" cmake.deps/deps.txt
        n=$((n + 1))
    done
    [ "$n" -eq 14 ] || { echo "expected 14 bundled sources, found $n"; return 1; }

    cmake -S cmake.deps -B .deps -G Ninja -D CMAKE_BUILD_TYPE=Release
    cmake --build .deps
    cmake -S . -B build -G Ninja -D CMAKE_BUILD_TYPE=Release -D CMAKE_INSTALL_PREFIX=/usr \
          -D CMAKE_INSTALL_LIBDIR=lib
    cmake --build build
}

package() {
    cd "neovim-$pkgver"
    DESTDIR="$pkgdir" cmake --install build
}
