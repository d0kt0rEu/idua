# hwdata 0.410, as in BLFS (page hwdata)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/hwdata-0.410.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --disable-blacklist
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
