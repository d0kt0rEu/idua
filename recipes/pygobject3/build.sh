# pygobject3 3.56.3, as in BLFS (page pygobject3)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/pygobject-3.56.3.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mv -v tests/test_gdbus.py{,.nouse}         &&
    mv -v tests/test_overrides_gtk.py{,.nouse}
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr --buildtype=release .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
