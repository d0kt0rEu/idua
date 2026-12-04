# fd 10.5.2
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/fd-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/fd "$pkgdir/usr/bin/fd"
    install -Dm644 doc/fd.1 "$pkgdir/usr/share/man/man1/fd.1"
    install -d "$pkgdir/usr/share/bash-completion/completions" "$pkgdir/usr/share/zsh/site-functions"
    target/release/fd --gen-completions bash > "$pkgdir/usr/share/bash-completion/completions/fd"
    target/release/fd --gen-completions zsh > "$pkgdir/usr/share/zsh/site-functions/_fd"
    install -Dm644 LICENSE-MIT "$pkgdir/usr/share/licenses/fd/LICENSE-MIT"
}
