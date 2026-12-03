# sudo, as in BLFS (without PAM: Idua has none yet)
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/sudo-$pkgver.tar.gz"
    cd "sudo-$pkgver" || return
    # The book: build with OpenSSL 4
    sed -e 's/\([->.a-zA-Z_]*\)->length/ASN1_STRING_length(\1)/' \
        -i lib/iolog/hostcheck.c
    ./configure --prefix=/usr         \
                --libexecdir=/usr/lib \
                --with-secure-path    \
                --with-env-editor     \
                --docdir=/usr/share/doc/sudo-$pkgver \
                --with-passprompt="[sudo] password for %p: "
    make
}

package() {
    cd "sudo-$pkgver" || return
    make DESTDIR="$pkgdir" install
    install -v -d -m750 "$pkgdir/etc/sudoers.d"
    cat > "$pkgdir/etc/sudoers.d/00-sudo" << "EOF"
Defaults secure_path="/usr/sbin:/usr/bin"
%wheel ALL=(ALL) ALL
EOF
    chmod 440 "$pkgdir/etc/sudoers.d/00-sudo"
}
