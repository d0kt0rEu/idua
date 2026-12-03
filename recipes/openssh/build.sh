# OpenSSH, as in BLFS. The sshd.service is Idua's own (files/): BLFS takes
# it from its blfs-systemd-units package.
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/openssh-$pkgver.tar.gz"
    cd "openssh-$pkgver" || return
    ./configure --prefix=/usr                            \
                --sysconfdir=/etc/ssh                    \
                --with-privsep-path=/var/lib/sshd        \
                --with-default-path=/usr/bin             \
                --with-superuser-path=/usr/sbin:/usr/bin \
                --with-pid-dir=/run
    make
}

package() {
    cd "openssh-$pkgver" || return
    make DESTDIR="$pkgdir" install
    install -v -m755    contrib/ssh-copy-id "$pkgdir/usr/bin"
    install -v -m644    contrib/ssh-copy-id.1 "$pkgdir/usr/share/man/man1"
    install -v -m755 -d "$pkgdir/usr/share/doc/openssh-$pkgver"
    install -v -m644    INSTALL LICENCE OVERVIEW README* \
                        "$pkgdir/usr/share/doc/openssh-$pkgver"
    install -v -Dm644   "$srcdir/files/sshd.service" -t "$pkgdir/usr/lib/systemd/system"
    # ssh-keysign is only for host-based login; no setuid helper by default
    chmod -f 755 "$pkgdir/usr/libexec/ssh-keysign" || true
}

# The book's privilege separation user and its empty home
post_install() {
    getent group sshd >/dev/null || groupadd -g 50 sshd
    getent passwd sshd >/dev/null ||
        useradd -c 'sshd PrivSep' -d /var/lib/sshd -g sshd -s /bin/false -u 50 sshd
    install -v -g sys -m700 -d /var/lib/sshd
}
