# sassc 3.6.2, as in BLFS (page sassc)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/sassc-3.6.2.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    tar -xf ../libsass-3.6.6.tar.gz &&
    pushd libsass-3.6.6 &&

    autoreconf -fi &&

    ./configure --prefix=/usr --disable-static &&
    make
    popd &&
    autoreconf -fi &&

    ./configure --prefix=/usr &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    make DESTDIR="$pkgdir" install
}
