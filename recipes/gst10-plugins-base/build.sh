# gst10-plugins-base 1.28.6, as in BLFS (page gst10-plugins-base)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gst-plugins-base-1.28.6.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup ..               \
          --prefix=/usr          \
          --buildtype=release    \
          --wrap-mode=nodownload &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
