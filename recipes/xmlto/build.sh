# xmlto 0.0.29, as in BLFS (page xmlto)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/xmlto-0.0.29.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    autoreconf -fiv                                  &&
    LINKS="/usr/bin/links" ./configure --prefix=/usr &&

    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
