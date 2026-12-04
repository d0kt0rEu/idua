# v4l-utils 1.32.0, as in BLFS (page v4l-utils)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/v4l-utils-1.32.0.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/^ir_bpf_enabled/s/=.*/= false/' utils/keytable/meson.build
    mkdir build &&
    cd    build &&

    meson setup ..            \
          --prefix=/usr       \
          --buildtype=release \
          -D gconv=disabled   \
          -D doxygen-doc=disabled &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    for prog in v4l2gl v4l2grab
    do
    mkdir -p "$pkgdir"/usr/bin
    cp -v contrib/test/$prog "$pkgdir"/usr/bin
    done
}
