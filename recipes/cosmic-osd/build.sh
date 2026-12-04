# cosmic-osd 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-osd-epoch-1.12.0
build() {
    tar -xf "$SOURCES/cosmic-osd-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    export POLKIT_AGENT_HELPER_1=/usr/lib/polkit-1/polkit-agent-helper-1
    cargo build --release --locked
}

package() {
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    just rootdir="$pkgdir" install
}
