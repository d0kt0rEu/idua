# libpsl, as in BLFS (without libidn2: it handles plain ASCII domains)
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/libpsl-$pkgver.tar.gz"
    cd "libpsl-$pkgver" || return
    mkdir build
    cd    build || return
    meson setup --prefix=/usr --buildtype=release
    ninja
}

package() {
    cd "libpsl-$pkgver/build" || return
    DESTDIR="$pkgdir" ninja install
}
