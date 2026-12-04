# links 2.30, as in BLFS (page Links)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/links-2.30.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed '/*strchr/s/cast_const_char //g' -i ftp.c
    ./configure --prefix=/usr --mandir=/usr/share/man &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -d -m755 "$pkgdir"/usr/share/doc/links-2.30
    mkdir -p "$pkgdir"/usr/share/doc/links-2.30
    install -v -m644 doc/links_cal/* KEYS BRAILLE_HOWTO "$pkgdir"/usr/share/doc/links-2.30
}
