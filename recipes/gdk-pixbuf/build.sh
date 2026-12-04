# gdk-pixbuf 2.44.7, as in BLFS (page gdk-pixbuf)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gdk-pixbuf-2.44.7.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup ..                \
          --prefix=/usr           \
          --buildtype=release     \
          -D png=disabled         \
          -D gif=disabled         \
          -D jpeg=disabled        \
          -D tiff=disabled        \
          -D thumbnailer=disabled \
          --wrap-mode=nofallback  \
          $(pkgconf glycin-2 || echo -D glycin=disabled) &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
