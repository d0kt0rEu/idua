# passt 2026_10_02.cba3570
# shellcheck shell=bash disable=SC2154,SC2164
_tag=2026_10_02.cba3570
build() {
    tar -xf "$SOURCES/passt-$_tag.tar.gz"
    cd "passt-$_tag"
    make VERSION="$_tag"
}
package() {
    cd "passt-$_tag"
    make DESTDIR="$pkgdir" prefix=/usr install
    install -Dm644 LICENSES/*.txt -t "$pkgdir/usr/share/licenses/passt/"
}
