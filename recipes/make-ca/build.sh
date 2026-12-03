# make-ca, as in BLFS
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/make-ca-$pkgver.tar.gz"
    cd "make-ca-$pkgver" || return
    # The book: mktemp's deprecated -t option
    sed '/mktemp/s/-t //' -i make-ca
}

package() {
    cd "make-ca-$pkgver" || return
    make DESTDIR="$pkgdir" install
    # where you put your own CA certificates (made on the system, below)
    install -vdm755 "$pkgdir/etc/ssl/local"
}

# Build the certificate stores now, and every week from then on.
# make-ca -g downloads Mozilla's list itself (checking the server against
# the root it ships); without network (the chroot may have no DNS) it
# uses the certdata.txt fetch-sources.sh downloaded on Arch.
post_install() {
    if ! /usr/sbin/make-ca -g; then
        echo "make-ca -g couldn't download; using $SOURCES/certdata.txt"
        /usr/sbin/make-ca -C "$SOURCES/certdata.txt"
    fi
    systemctl enable update-pki.timer
}
