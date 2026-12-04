# noto-fonts: the variable TTFs from each zip (unzipped with Python's zipfile,
# so the build needs nothing beyond the base system)
# shellcheck shell=bash disable=SC2154
build() {
    local z
    for z in NotoSans-v2.015 NotoSerif-v2.015 NotoSansMono-v2.014; do
        python3 -m zipfile -e "$SOURCES/$z.zip" "$z"
    done
}
package() {
    install -d "$pkgdir/usr/share/fonts/noto"
    find . -path '*/full/variable-ttf/*.ttf' -exec install -m644 {} "$pkgdir/usr/share/fonts/noto/" \;
    find . -name OFL.txt | head -n1 | xargs -r -I{} install -Dm644 {} "$pkgdir/usr/share/licenses/noto-fonts/OFL.txt"
}

post_install() {
    fc-cache -s /usr/share/fonts/noto 2>/dev/null || true
}
