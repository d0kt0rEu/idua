# wireplumber 0.5.15, as in BLFS (page wireplumber)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/wireplumber-0.5.15.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr --buildtype=release -D system-lua=true .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    mkdir -p "$pkgdir/usr/share/doc"
    mv -v "$pkgdir"/usr/share/doc/wireplumber{,-0.5.15}
}
