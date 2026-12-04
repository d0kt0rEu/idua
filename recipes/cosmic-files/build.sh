# cosmic-files 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-files-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-files-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    export VERGEN_GIT_COMMIT_DATE=2026-01-01 VERGEN_GIT_SHA=unknown
    cargo build --release --locked
    cargo build --release --locked --package cosmic-files-applet
    cargo build --release --locked --package cosmic-files-thumbnailer
}

package() {
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    just rootdir="$pkgdir" install
}
