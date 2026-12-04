# crun 1.31: the release tarball has configure and libocispec's generated code.
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/crun-$pkgver.tar.gz"
    cd "crun-$pkgver"
    ./configure --prefix=/usr --disable-static
    make
}
package() {
    cd "crun-$pkgver"
    make DESTDIR="$pkgdir" install
}
