# cosmic-workspaces 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-workspaces-epoch-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-workspaces-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    cargo build --release --locked
}

package() {
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    make DESTDIR="$pkgdir" install
}
