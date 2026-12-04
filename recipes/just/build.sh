# just 1.59.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/just-$pkgver.tar.gz"
    cd "just-$pkgver"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    cargo build --release --locked
}
package() {
    cd "just-$pkgver"
    install -Dm755 target/release/just -t "$pkgdir/usr/bin/"
    install -d "$pkgdir/usr/share/man/man1" "$pkgdir/usr/share/bash-completion/completions" "$pkgdir/usr/share/zsh/site-functions"
    target/release/just --man > "$pkgdir/usr/share/man/man1/just.1"
    target/release/just --completions bash > "$pkgdir/usr/share/bash-completion/completions/just"
    target/release/just --completions zsh > "$pkgdir/usr/share/zsh/site-functions/_just"
}
