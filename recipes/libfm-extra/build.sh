# libfm-extra 1.3.2, as in BLFS (page libfm-extra)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libfm-1.3.2.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr     \
                --sysconfdir=/etc \
                --with-extra-only \
                --with-gtk=no     \
                --disable-static  &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
