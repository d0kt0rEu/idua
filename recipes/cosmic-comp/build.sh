# cosmic-comp 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-comp-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-comp-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    # upstream's release profile links with fat LTO: many minutes on one
    # core for a few percent; thin LTO links in parallel
    export CARGO_PROFILE_RELEASE_LTO=thin
    cargo build --release --locked
}

package() {
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    just rootdir="$pkgdir" install
}
