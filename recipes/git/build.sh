# git, as in BLFS. Two changes:
#   NO_RUST=1          Idua has no Rust compiler yet (the book's own fallback)
#   INSTALL_SYMLINKS=1 git's ~130 built-in commands become symlinks to git,
#                      not hardlinks (as on Arch): pwpm would store every
#                      hardlink as a full copy
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/git-$pkgver.tar.xz"
    cd "git-$pkgver" || return
    ./configure --prefix=/usr                   \
                --with-gitconfig=/etc/gitconfig \
                --with-python=python3           \
                --with-libpcre2
    make NO_RUST=1
}

package() {
    cd "git-$pkgver" || return
    make NO_RUST=1 INSTALL_SYMLINKS=1 \
         perllibdir=/usr/lib/perl5/5.44/site_perl \
         DESTDIR="$pkgdir" install
}
