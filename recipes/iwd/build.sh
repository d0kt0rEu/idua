# iwd. Not in BLFS; upstream's build, with man pages off (they need
# rst2man, which Idua doesn't have).
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/iwd-$pkgver.tar.xz"
    cd "iwd-$pkgver" || return
    ./configure --prefix=/usr                \
                --sysconfdir=/etc            \
                --localstatedir=/var         \
                --libexecdir=/usr/libexec    \
                --disable-manual-pages
    make
}

package() {
    cd "iwd-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
