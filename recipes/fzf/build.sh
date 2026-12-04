# fzf 0.75.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/fzf-$pkgver.tar.gz"
    cd "fzf-$pkgver"
    export GOFLAGS=-buildvcs=false
    go build -trimpath -buildmode=pie -mod=readonly -modcacherw -ldflags "-linkmode=external -X main.version=$pkgver -X main.revision=idua" -o fzf .
}
package() {
    cd "fzf-$pkgver"
    install -Dm755 fzf "$pkgdir/usr/bin/fzf"
    install -Dm755 bin/fzf-tmux "$pkgdir/usr/bin/fzf-tmux"
    install -Dm644 man/man1/fzf.1 "$pkgdir/usr/share/man/man1/fzf.1"
    install -Dm644 man/man1/fzf-tmux.1 "$pkgdir/usr/share/man/man1/fzf-tmux.1"
    install -Dm644 shell/completion.bash "$pkgdir/usr/share/fzf/completion.bash"
    install -Dm644 shell/key-bindings.bash "$pkgdir/usr/share/fzf/key-bindings.bash"
    install -Dm644 shell/completion.zsh "$pkgdir/usr/share/fzf/completion.zsh"
    install -Dm644 shell/key-bindings.zsh "$pkgdir/usr/share/fzf/key-bindings.zsh"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/fzf/LICENSE"
}
