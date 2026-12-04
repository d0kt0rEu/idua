# glib2 2.88.3 with gobject-introspection 1.86.0, as in BLFS (page glib2).
# Edited by hand: the book's two installs in the middle of the build kept.
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/glib-2.88.3.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/glib-skip_warnings-1.patch"
    mkdir build &&
    cd    build &&

    meson setup ..                  \
          --prefix=/usr             \
          --buildtype=release       \
          -D introspection=disabled \
          -D glib_debug=disabled    \
          -D man-pages=enabled      \
          -D sysprof=disabled       &&
    ninja
    # BLFS installs this first glib (no introspection) to build
    # gobject-introspection against it, then glib again with introspection.
    # The build root is thrown away; the package gets both, below.
    ninja install
    tar xf "$SOURCES/gobject-introspection-1.86.0.tar.xz" &&

    meson setup gobject-introspection-1.86.0 gi-build \
                --prefix=/usr --buildtype=release     &&
    ninja -C gi-build
    ninja -C gi-build install
    meson configure -D introspection=enabled &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    DESTDIR="$pkgdir" ninja -C gi-build install
}
