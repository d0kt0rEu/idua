# p11-kit, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/p11-kit-$pkgver.tar.xz"
    cd "p11-kit-$pkgver" || return
    # The book: `trust extract-compat` (and update-ca-certificates, below)
    # hands the work to make-ca, which keeps the certificate stores.
    sed '20,$ d' -i trust/trust-extract-compat
    cat >> trust/trust-extract-compat << "EOF"
# Copy existing anchor modifications to /etc/ssl/local
/usr/libexec/make-ca/copy-trust-modifications

# Update trust stores
/usr/sbin/make-ca -r
EOF
    mkdir p11-build
    cd    p11-build || return
    meson setup ..            \
          --prefix=/usr       \
          --buildtype=release \
          -D trust_paths=/etc/pki/anchors
    ninja
}

package() {
    cd "p11-kit-$pkgver/p11-build" || return
    DESTDIR="$pkgdir" ninja install
    ln -sfv /usr/libexec/p11-kit/trust-extract-compat "$pkgdir/usr/bin/update-ca-certificates"
    ln -sfv ./pkcs11/p11-kit-trust.so "$pkgdir/usr/lib/libnssckbi.so"
}
