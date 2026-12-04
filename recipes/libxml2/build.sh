# libxml2 2.15.3, as in BLFS (page libxml2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libxml2-2.15.3.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i "/'git'/,+3d" meson.build
    mkdir build &&
    cd    build &&

    meson setup ..            \
          --prefix=/usr       \
          --buildtype=release \
          -D history=enabled  \
          -D icu=enabled      &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    sed "s/--static/--shared/" -i "$pkgdir"/usr/bin/xml2-config
}
