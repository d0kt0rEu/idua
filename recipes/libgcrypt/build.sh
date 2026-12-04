# libgcrypt 1.12.2, as in BLFS (page libgcrypt)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libgcrypt-1.12.2.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr &&
    make                      &&

    make -C doc html                                                       &&
    makeinfo --html --no-split -o doc/gcrypt_nochunks.html doc/gcrypt.texi &&
    makeinfo --plaintext       -o doc/gcrypt.txt           doc/gcrypt.texi
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -dm755 "$pkgdir"/usr/share/doc/libgcrypt-1.12.2
    mkdir -p "$pkgdir"/usr/share/doc/libgcrypt-1.12.2
    install -v -m644 README doc/{README.apichanges,fips*,libgcrypt*} "$pkgdir"/usr/share/doc/libgcrypt-1.12.2
    install -v -dm755 "$pkgdir"/usr/share/doc/libgcrypt-1.12.2/html
    mkdir -p "$pkgdir/usr/share/doc/libgcrypt-1.12.2"
    install -v -m644 doc/gcrypt.html/* "$pkgdir"/usr/share/doc/libgcrypt-1.12.2/html
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/gcrypt_nochunks.html "$pkgdir"/usr/share/doc/libgcrypt-1.12.2
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/gcrypt.{txt,texi} "$pkgdir"/usr/share/doc/libgcrypt-1.12.2
}
