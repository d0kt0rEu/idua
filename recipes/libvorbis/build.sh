# libvorbis 1.3.7, as in BLFS (page libvorbis)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libvorbis-1.3.7.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --disable-static &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/Vorbis* "$pkgdir"/usr/share/doc/libvorbis-1.3.7
}
