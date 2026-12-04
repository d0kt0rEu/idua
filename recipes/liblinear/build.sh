# liblinear 250, as in BLFS (page liblinear)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/liblinear-250.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make lib
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -p "$pkgdir"/usr/include
    install -vm644 linear.h "$pkgdir"/usr/include
    mkdir -p "$pkgdir"/usr/lib
    install -vm755 liblinear.so.6 "$pkgdir"/usr/lib
    ln -sfv liblinear.so.6 "$pkgdir"/usr/lib/liblinear.so
}
