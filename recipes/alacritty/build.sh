# alacritty 0.17.0
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/alacritty-$pkgver.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo}
    cargo build --release --locked 
    pwd > ../.cwd
}
package() {
    cd "$(cat .cwd)"
    install -Dm755 target/release/alacritty "$pkgdir/usr/bin/alacritty"
    install -Dm644 extra/linux/Alacritty.desktop "$pkgdir/usr/share/applications/Alacritty.desktop"
    install -Dm644 extra/linux/org.alacritty.Alacritty.appdata.xml "$pkgdir/usr/share/metainfo/org.alacritty.Alacritty.appdata.xml"
    install -Dm644 extra/logo/alacritty-term.svg "$pkgdir/usr/share/pixmaps/Alacritty.svg"
    install -Dm644 extra/completions/alacritty.bash "$pkgdir/usr/share/bash-completion/completions/alacritty"
    install -Dm644 extra/completions/_alacritty "$pkgdir/usr/share/zsh/site-functions/_alacritty"
    install -d "$pkgdir/usr/share/terminfo"
    tic -xe alacritty,alacritty-direct -o "$pkgdir/usr/share/terminfo" extra/alacritty.info
    install -Dm644 LICENSE-MIT "$pkgdir/usr/share/licenses/alacritty/LICENSE-MIT"
}
