# hatchling 1.32.0, as in BLFS (page hatchling)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/hatchling-1.32.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    pip3 wheel -w dist --no-build-isolation --no-deps --no-cache-dir $PWD
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    pip3 install --root="$pkgdir" --ignore-installed --no-index --find-links dist --no-user hatchling
}
