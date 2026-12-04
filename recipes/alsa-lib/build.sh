# alsa-lib 1.2.16.1, as in BLFS (page alsa-lib)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/alsa-lib-1.2.16.1.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    tar -C "$pkgdir"/usr/share/alsa --strip-components=1 -xf "$SOURCES/alsa-ucm-conf-1.2.16.1.tar.bz2"
}
