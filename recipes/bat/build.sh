# bat 0.27.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/bat-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/bat "$pkgdir/usr/bin/bat"
    out=$(find target/release/build -path '*/bat-*/out/assets' -type d | head -n1)
    install -Dm644 "$out/manual/bat.1" "$pkgdir/usr/share/man/man1/bat.1"
    install -Dm644 "$out/completions/bat.bash" "$pkgdir/usr/share/bash-completion/completions/bat"
    install -Dm644 "$out/completions/bat.zsh" "$pkgdir/usr/share/zsh/site-functions/_bat"
    install -Dm644 LICENSE-MIT "$pkgdir/usr/share/licenses/bat/LICENSE-MIT"
}
