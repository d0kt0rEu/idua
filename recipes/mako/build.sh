# mako 1.4.1, as in BLFS (page Mako)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/mako-1.4.1.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    pip3 wheel -w dist --no-build-isolation --no-deps --no-cache-dir $PWD
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    pip3 install --root="$pkgdir" --ignore-installed --no-deps --no-index --find-links dist --no-user Mako
}
