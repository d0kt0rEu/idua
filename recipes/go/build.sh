# go 1.27.4
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    mkdir bootstrap
    tar -xf "$SOURCES/go$pkgver.linux-amd64.tar.gz" -C bootstrap
    tar -xf "$SOURCES/go$pkgver.src.tar.gz"
    cd go/src
    GOROOT_BOOTSTRAP=$PWD/../../bootstrap/go ./make.bash -v
}
package() {
    cd go
    install -d "$pkgdir/usr/lib/go" "$pkgdir/usr/bin"
    cp -a bin pkg src lib misc api test VERSION go.env "$pkgdir/usr/lib/go/"
    rm -rf "$pkgdir"/usr/lib/go/pkg/obj "$pkgdir"/usr/lib/go/pkg/bootstrap
    ln -s ../lib/go/bin/go "$pkgdir/usr/bin/go"
    ln -s ../lib/go/bin/gofmt "$pkgdir/usr/bin/gofmt"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/go/LICENSE"
}
