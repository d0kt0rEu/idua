# curl, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/curl-$pkgver.tar.xz"
    cd "curl-$pkgver" || return
    ./configure --prefix=/usr    \
                --disable-static \
                --with-openssl   \
                --with-ca-path=/etc/ssl/certs
    make
}

package() {
    cd "curl-$pkgver" || return
    make DESTDIR="$pkgdir" install
    rm -rf docs/examples/.deps
    find docs \( -name Makefile\* -o  \
                 -name \*.1       -o  \
                 -name \*.3       -o  \
                 -name CMakeLists.txt \) -delete
    mkdir -p "$pkgdir/usr/share/doc"
    cp -v -R docs -T "$pkgdir/usr/share/doc/curl-$pkgver"
}
