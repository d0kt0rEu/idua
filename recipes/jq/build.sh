# jq 1.8.2
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/jq-$pkgver.tar.gz"
    cd "jq-$pkgver"
    # the regex library comes with jq's sources
    ./configure --prefix=/usr --disable-static --disable-docs --with-oniguruma=builtin
    make
}
package() {
    cd "jq-$pkgver"
    make DESTDIR="$pkgdir" install
}
