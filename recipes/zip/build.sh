# zip 3.0, as in BLFS (page zip)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/zip30.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make -f unix/Makefile generic CC="gcc -std=gnu89"
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make prefix="$pkgdir/usr" MANDIR="$pkgdir/usr/share/man/man1" -f unix/Makefile install
}
