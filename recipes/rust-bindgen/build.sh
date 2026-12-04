# rust-bindgen 0.72.1, as in BLFS (page rust-bindgen)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/rust-bindgen-0.72.1.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    cargo build --release
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -p "$pkgdir"/usr/bin
    install -v -m755 target/release/bindgen "$pkgdir"/usr/bin
    install -d "$pkgdir"/usr/share/bash-completion/completions "$pkgdir"/usr/share/zsh/site-functions
    target/release/bindgen --generate-shell-completions bash > "$pkgdir"/usr/share/bash-completion/completions/bindgen
    target/release/bindgen --generate-shell-completions zsh  > "$pkgdir"/usr/share/zsh/site-functions/_bindgen
}
