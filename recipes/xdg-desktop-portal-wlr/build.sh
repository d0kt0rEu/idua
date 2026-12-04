# xdg-desktop-portal-wlr 0.8.3, as in BLFS (page xdg-desktop-portal-wlr)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/xdg-desktop-portal-wlr-0.8.3.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr       \
                --buildtype=release \
                .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    mkdir -p "$pkgdir/usr/share/xdg-desktop-portal"
    cat > "$pkgdir"/usr/share/xdg-desktop-portal/wlr-portals.conf << "EOF"
[preferred]
default=wlr
EOF
}
