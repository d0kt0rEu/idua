# unzip 6.0, as in BLFS (page unzip)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/unzip60.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/unzip-6.0-consolidated_fixes-1.patch"
    patch -Np1 -i "$SOURCES/unzip-6.0-gcc14-1.patch"
    make -f unix/Makefile generic
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" prefix=/usr MANDIR=/usr/share/man/man1 -f unix/Makefile install
}
