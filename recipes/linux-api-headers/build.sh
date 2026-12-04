# linux-api-headers: LFS 5.4, into $pkgdir
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/linux-$pkgver.tar.xz"
    cd "linux-$pkgver" || return
    make mrproper
    make headers
    find usr/include -type f ! -name '*.h' -delete
}

package() {
    cd "linux-$pkgver" || return
    mkdir -p "$pkgdir/usr"
    cp -r usr/include "$pkgdir/usr"
}
