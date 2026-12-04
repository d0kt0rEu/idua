# ripgrep 16.0.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/ripgrep-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/rg "$pkgdir/usr/bin/rg"
    install -d "$pkgdir/usr/share/man/man1" "$pkgdir/usr/share/bash-completion/completions" "$pkgdir/usr/share/zsh/site-functions"
    target/release/rg --generate man > "$pkgdir/usr/share/man/man1/rg.1"
    target/release/rg --generate complete-bash > "$pkgdir/usr/share/bash-completion/completions/rg"
    target/release/rg --generate complete-zsh > "$pkgdir/usr/share/zsh/site-functions/_rg"
    install -Dm644 LICENSE-MIT "$pkgdir/usr/share/licenses/ripgrep/LICENSE-MIT"
}
