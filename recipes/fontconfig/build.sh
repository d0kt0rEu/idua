# fontconfig 2.18.3, as in BLFS (page fontconfig)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/fontconfig-2.18.3.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr        \
                --sysconfdir=/etc    \
                --localstatedir=/var \
                --disable-docs       \
                --docdir=/usr/share/doc/fontconfig-2.18.3 &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -dm755 "$pkgdir"/usr/share/{man/man{1,3,5},doc/fontconfig-2.18.3}
    mkdir -p "$pkgdir"/usr/share/man/man1
    install -v -m644 fc-*/*.1 "$pkgdir"/usr/share/man/man1
    mkdir -p "$pkgdir"/usr/share/man/man3
    install -v -m644 doc/*.3 "$pkgdir"/usr/share/man/man3
    mkdir -p "$pkgdir"/usr/share/man/man5
    install -v -m644 doc/fonts-conf.5 "$pkgdir"/usr/share/man/man5
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/*.{pdf,sgml,txt,html} "$pkgdir"/usr/share/doc/fontconfig-2.18.3
}
