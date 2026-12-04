# libsndfile 1.2.2, as in BLFS (page libsndfile)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libsndfile-1.2.2.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/typedef enum/,/bool ;/d' src/ALAC/alac_{en,de}coder.c
    ./configure --prefix=/usr    \
                --docdir=/usr/share/doc/libsndfile-1.2.2 &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
