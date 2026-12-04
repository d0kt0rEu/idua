# adwaita-icon-theme 50.0, as in BLFS (page adwaita-icon-theme)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/adwaita-icon-theme-50.0.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    rm -rf "$pkgdir"/usr/share/icons/Adwaita/
    DESTDIR="$pkgdir" ninja install
}
