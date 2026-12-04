# distrobox 1.8.2.6: upstream's install script, into the package
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/distrobox-$pkgver.tar.gz"
}
package() {
    cd "distrobox-$pkgver"
    ./install --prefix "$pkgdir/usr"
}
