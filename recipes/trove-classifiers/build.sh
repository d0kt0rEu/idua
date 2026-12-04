# trove-classifiers 2026.6.1.19, as in BLFS (page trove-classifiers)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/trove_classifiers-2026.6.1.19.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/calver/s/^/#/;$iversion="2026.6.1.19"' setup.py
    pip3 wheel -w dist --no-build-isolation --no-deps --no-cache-dir $PWD
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    pip3 install --root="$pkgdir" --ignore-installed --no-index --find-links dist --no-user trove-classifiers
}
