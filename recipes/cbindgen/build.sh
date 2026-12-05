# cbindgen 0.29.4, as in BLFS (page cbindgen)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/cbindgen-0.29.4.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    cargo build --release
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    install -Dm755 target/release/cbindgen "$pkgdir"/usr/bin/cbindgen
}
