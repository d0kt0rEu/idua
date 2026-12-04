# ostree 2026.7
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/libostree-$pkgver.tar.xz"
    cd "libostree-$pkgver"
    ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static \
                --with-curl --with-openssl --without-soup3 --disable-gtk-doc --disable-man \
                --with-systemdsystemunitdir=/usr/lib/systemd/system
    make
}
package() {
    cd "libostree-$pkgver"
    make DESTDIR="$pkgdir" install
}
