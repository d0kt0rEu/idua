# nftables: JSON support (jansson), readline for nft -i, no man pages (they
# need asciidoc), no Python bindings
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/nftables-$pkgver.tar.xz"
    cd "nftables-$pkgver" || return
    ./configure --prefix=/usr --sysconfdir=/etc --disable-static \
                --with-json --with-cli=readline --disable-man-doc --disable-python
    make
}

package() {
    cd "nftables-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
