# alsa-utils 1.2.15.3, as in BLFS (page alsa-utils)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/alsa-utils-1.2.15.3.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --disable-alsaconf \
                --disable-bat      \
                --disable-xmlto    \
                --with-curses=ncursesw &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
