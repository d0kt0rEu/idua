# zoxide 0.11.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/zoxide-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/zoxide "$pkgdir/usr/bin/zoxide"
    install -d "$pkgdir/usr/share/man/man1"
    install -m644 man/man1/*.1 "$pkgdir/usr/share/man/man1/"
    install -Dm644 contrib/completions/zoxide.bash "$pkgdir/usr/share/bash-completion/completions/zoxide"
    install -Dm644 contrib/completions/_zoxide "$pkgdir/usr/share/zsh/site-functions/_zoxide"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/zoxide/LICENSE"
}
