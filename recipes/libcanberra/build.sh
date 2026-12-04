# libcanberra 0.30, as in BLFS (page libcanberra)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libcanberra-0.30.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/libcanberra-0.30-wayland-1.patch"
    ./configure --prefix=/usr --disable-oss &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" docdir=/usr/share/doc/libcanberra-0.30 install
}
