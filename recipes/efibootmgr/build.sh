# efibootmgr, as in BLFS, with Idua's name for its default EFI folder
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/efibootmgr-$pkgver.tar.gz"
    cd "efibootmgr-$pkgver" || return
    make EFIDIR=idua EFI_LOADER=BOOTX64.EFI
}

package() {
    cd "efibootmgr-$pkgver" || return
    make install EFIDIR=idua DESTDIR="$pkgdir"
}
