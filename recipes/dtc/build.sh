# dtc 1.8.1, as in BLFS (page dtc)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/dtc-1.8.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup ..                 \
          --prefix=/usr            \
          --buildtype=release      \
          --default-library=shared \
          -D python=disabled       &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    mkdir -p "$pkgdir/usr/share/doc"
    cp -R ../Documentation -T "$pkgdir"/usr/share/doc/dtc-1.8.1
}
