# efivar, as in BLFS (its test suite can trigger firmware bugs: not run)
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/efivar-$pkgver.tar.gz"
    cd "efivar-$pkgver" || return
    patch -Np1 -i "$SOURCES/efivar-$pkgver-upstream_fixes-1.patch"
    make ENABLE_DOCS=0
}

package() {
    cd "efivar-$pkgver" || return
    make install ENABLE_DOCS=0 LIBDIR=/usr/lib DESTDIR="$pkgdir"
    install -vdm755 "$pkgdir/usr/share/man/man1" "$pkgdir/usr/share/man/man3"
    install -vm644 docs/efivar.1 "$pkgdir/usr/share/man/man1"
    install -vm644 docs/*.3      "$pkgdir/usr/share/man/man3"
}
