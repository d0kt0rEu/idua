# cosmic-notifications 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-notifications-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-notifications-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    cargo build --release --locked
}

package() {
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    just rootdir="$pkgdir" install
}
