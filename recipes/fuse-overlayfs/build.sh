# fuse-overlayfs 1.18
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/fuse-overlayfs-$pkgver.tar.gz"
    cd "fuse-overlayfs-$pkgver"
    ./autogen.sh
    ./configure --prefix=/usr
    make
}
package() {
    cd "fuse-overlayfs-$pkgver"
    make DESTDIR="$pkgdir" install
}
