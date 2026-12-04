# cpio 2.15, as in BLFS (page cpio)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/cpio-2.15.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -e "/^extern int (\*xstat)/s/()/(const char * restrict,  struct stat * restrict)/" \
        -i src/extern.h
    sed -e "/^int (\*xstat)/s/()/(const char * restrict,  struct stat * restrict)/" \
        -i src/global.c
    ./configure --prefix=/usr \
                --enable-mt   \
                --with-rmt=/usr/libexec/rmt &&
    make &&
    makeinfo --html            -o doc/html      doc/cpio.texi &&
    makeinfo --html --no-split -o doc/cpio.html doc/cpio.texi &&
    makeinfo --plaintext       -o doc/cpio.txt  doc/cpio.texi
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -m755 -d "$pkgdir"/usr/share/doc/cpio-2.15/html
    mkdir -p "$pkgdir/usr/share/doc/cpio-2.15"
    install -v -m644 doc/html/* "$pkgdir"/usr/share/doc/cpio-2.15/html
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/cpio.{html,txt} "$pkgdir"/usr/share/doc/cpio-2.15
}
