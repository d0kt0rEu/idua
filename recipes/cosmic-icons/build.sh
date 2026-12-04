# cosmic-icons 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-icons-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-icons-$pkgver.tar.gz"
    cd "$_dir"
    :
}

package() {
    cd "$_dir"
    just rootdir="$pkgdir" install
}
