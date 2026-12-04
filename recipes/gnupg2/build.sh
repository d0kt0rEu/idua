# gnupg2 2.5.21, as in BLFS (page gnupg2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gnupg-2.5.21.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    ../configure --prefix=/usr        \
                 --localstatedir=/var \
                 --sysconfdir=/etc    \
                 --docdir=/usr/share/doc/gnupg-2.5.21 &&
    make &&

    makeinfo --html --no-split -I doc -o doc/gnupg_nochunks.html ../doc/gnupg.texi &&
    makeinfo --plaintext       -I doc -o doc/gnupg.txt           ../doc/gnupg.texi &&
    make -C doc html
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -m755 -d "$pkgdir"/usr/share/doc/gnupg-2.5.21/html
    mkdir -p "$pkgdir/usr/share/doc/gnupg-2.5.21/html"
    install -v -m644 doc/gnupg_nochunks.html "$pkgdir"/usr/share/doc/gnupg-2.5.21/html/gnupg.html
    mkdir -p "$pkgdir"/usr/share/doc/gnupg-2.5.21
    install -v -m644 ../doc/*.texi doc/gnupg.txt "$pkgdir"/usr/share/doc/gnupg-2.5.21
    mkdir -p "$pkgdir/usr/share/doc/gnupg-2.5.21"
    install -v -m644 doc/gnupg.html/* "$pkgdir"/usr/share/doc/gnupg-2.5.21/html
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/gnupg.pdf "$pkgdir"/usr/share/doc/gnupg-2.5.21
}
