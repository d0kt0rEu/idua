# luajit 20260213, as in BLFS (page luajit)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/luajit-20260213.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make PREFIX=/usr amalg
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" PREFIX=/usr install
    rm -v "$pkgdir"/usr/lib/libluajit-5.1.a
}
