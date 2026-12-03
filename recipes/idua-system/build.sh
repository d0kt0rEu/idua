# shellcheck shell=bash disable=SC2154
package() {
    install -d "$pkgdir/usr/share/doc/idua-system"
    cat > "$pkgdir/usr/share/doc/idua-system/README" << 'END'
idua-system pulls in a whole Idua system: the LFS base, idua-base, pwpm,
the kernel and its firmware, Limine and efibootmgr, CA certificates, curl,
iwd (Wi-Fi) and sudo. See pwpm -q idua-system for the list.
END
}
