# lazygit 0.67.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/lazygit-$pkgver.tar.gz"
    cd "lazygit-$pkgver"
    export GOFLAGS="-buildvcs=false -mod=vendor"
    go build -trimpath -buildmode=pie -modcacherw -ldflags "-linkmode=external -X main.version=$pkgver -X main.buildSource=idua" -o lazygit .
}
package() {
    cd "lazygit-$pkgver"
    install -Dm755 lazygit "$pkgdir/usr/bin/lazygit"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/lazygit/LICENSE"
}
