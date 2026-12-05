# tree 2.3.2, as in BLFS (page tree)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/unix-tree-2.3.2.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make PREFIX="$pkgdir/usr" MANDIR="$pkgdir/usr/share/man" install
}
