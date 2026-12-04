# libnftnl 0, as in BLFS (page libnftnl)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libnftnl-.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir/"
    mv "$pkgdir"/usr/lib/libnftnl.so.* "$pkgdir"/lib
    ln -sfv ../../lib/$(readlink /usr/lib/libnftnl.so) "$pkgdir"/usr/lib/libnftnl.so
}
