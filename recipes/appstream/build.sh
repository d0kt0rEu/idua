# appstream 1.1.6, as in BLFS (page appstream)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/AppStream-1.1.6.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr            \
                --buildtype=release      \
                -D apidocs=false         \
                -D bash-completion=false \
                -D stemming=false   .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    mkdir -p "$pkgdir/usr/share/doc"
    mv -v "$pkgdir"/usr/share/doc/appstream{,-1.1.6}
}
