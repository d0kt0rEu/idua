# parted 3.7, as in BLFS (page parted)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/parted-3.7.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --disable-static &&
    make &&

    make -C doc html                                       &&
    makeinfo --html      -o doc/html       doc/parted.texi &&
    makeinfo --plaintext -o doc/parted.txt doc/parted.texi
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -m755 -d "$pkgdir"/usr/share/doc/parted-3.7/html
    mkdir -p "$pkgdir/usr/share/doc/parted-3.7"
    install -v -m644 doc/html/* "$pkgdir"/usr/share/doc/parted-3.7/html
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/{FAT,API.md,parted.{txt,html}} "$pkgdir"/usr/share/doc/parted-3.7
}
