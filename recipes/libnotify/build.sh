# libnotify 0.8.8, as in BLFS (page libnotify)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libnotify-0.8.8.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr       \
                --buildtype=release \
                -D gtk_doc=false    \
                -D man=false        \
                -D tests=false      \
                ..                  &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    if [ -e /usr/share/doc/libnotify ]; then
    rm -rf "$pkgdir"/usr/share/doc/libnotify-0.8.8
    mkdir -p "$pkgdir/usr/share/doc"
    mv -v "$pkgdir"/usr/share/doc/libnotify{,-0.8.8}
    fi
}
