# eza 0.23.5
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/eza-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/eza "$pkgdir/usr/bin/eza"
    install -Dm644 completions/bash/eza "$pkgdir/usr/share/bash-completion/completions/eza"
    install -Dm644 completions/zsh/_eza "$pkgdir/usr/share/zsh/site-functions/_eza"
    install -Dm644 LICENSE.txt "$pkgdir/usr/share/licenses/eza/LICENSE.txt"
}
