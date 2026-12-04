# shellcheck shell=bash disable=SC2154
package() {
    install -d "$pkgdir/usr/share/doc/base-devel"
    cat > "$pkgdir/usr/share/doc/base-devel/README" << 'END'
base-devel is what every package build starts from: the LFS base, idua-base,
pwpm, CA certificates and curl.
END
}
