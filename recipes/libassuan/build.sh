# libassuan 3.0.2, as in BLFS (page libassuan)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libassuan-3.0.2.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr &&
    make                      &&

    make -C doc html                                                       &&
    makeinfo --html --no-split -o doc/assuan_nochunks.html doc/assuan.texi &&
    makeinfo --plaintext       -o doc/assuan.txt           doc/assuan.texi
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -dm755 "$pkgdir"/usr/share/doc/libassuan-3.0.2/html
    mkdir -p "$pkgdir/usr/share/doc/libassuan-3.0.2"
    install -v -m644 doc/assuan.html/* "$pkgdir"/usr/share/doc/libassuan-3.0.2/html
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/assuan_nochunks.html "$pkgdir"/usr/share/doc/libassuan-3.0.2
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/assuan.{txt,texi} "$pkgdir"/usr/share/doc/libassuan-3.0.2
}
