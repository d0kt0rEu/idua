# nettle 4.0, as in BLFS (page nettle)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/nettle-4.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --disable-static &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    chmod -v 755 "$pkgdir"/usr/lib/lib{hogweed,nettle}.so
    install -v -m755 -d "$pkgdir"/usr/share/doc/nettle-4.0
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 nettle.{html,pdf} "$pkgdir"/usr/share/doc/nettle-4.0
}
