# starship 1.27.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/starship-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/starship "$pkgdir/usr/bin/starship"
    install -d "$pkgdir/usr/share/bash-completion/completions" "$pkgdir/usr/share/zsh/site-functions"
    target/release/starship completions bash > "$pkgdir/usr/share/bash-completion/completions/starship"
    target/release/starship completions zsh > "$pkgdir/usr/share/zsh/site-functions/_starship"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/starship/LICENSE"
}
