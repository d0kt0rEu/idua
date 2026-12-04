# openjpeg2 2.5.4, as in BLFS (page openjpeg2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/openjpeg-2.5.4.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir -v build &&
    cd       build &&

    cmake -D CMAKE_BUILD_TYPE=Release  \
          -D CMAKE_INSTALL_PREFIX=/usr \
          -D BUILD_STATIC_LIBS=OFF ..  &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir"/usr/share/man
    cp -rv ../doc/man -T "$pkgdir"/usr/share/man
}
