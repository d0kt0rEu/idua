# cosmic-wallpapers 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-wallpapers-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-wallpapers-$pkgver.tar.gz"
    cd "$_dir"
    :
}

package() {
    cd "$_dir"
    make DESTDIR="$pkgdir" install
}
