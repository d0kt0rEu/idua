# gtk-doc 1.36.1, as in BLFS (page gtk-doc)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gtk-doc-1.36.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir -p build &&
    cd       build &&

    meson setup ..            \
          --prefix=/usr       \
          --buildtype=release \
          -D tests=false      &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
