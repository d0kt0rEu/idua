# noto-fonts-cjk 2.004: the OTC from upstream's release zip
# shellcheck shell=bash disable=SC2154
build() {
    python3 -m zipfile -e "$SOURCES/NotoSansCJK-$pkgver-OTC.zip" cjk
}
package() {
    install -d "$pkgdir/usr/share/fonts/noto-cjk"
    find cjk -name '*.tt[cf]' -exec install -m644 {} "$pkgdir/usr/share/fonts/noto-cjk/" \;
    find cjk -name 'LICENSE*' | head -n1 | xargs -r -I{} install -Dm644 {} "$pkgdir/usr/share/licenses/noto-fonts-cjk/LICENSE"
}

post_install() {
    fc-cache -s /usr/share/fonts/noto-cjk 2>/dev/null || true
}
