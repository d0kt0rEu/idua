# aardvark-dns 2.1.0: cargo from the vendored crates, into /usr/libexec/podman
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/aardvark-dns-$pkgver.tar.gz"
    cd "aardvark-dns-$pkgver"
    tar -xf "$SOURCES/aardvark-dns-v$pkgver-vendor.tar.gz"
    mkdir -p .cargo
    printf '[source.crates-io]\nreplace-with = "vendored-sources"\n\n[source.vendored-sources]\ndirectory = "vendor"\n' > .cargo/config.toml
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home} CARGO_NET_OFFLINE=true
    make PREFIX=/usr build
}
package() {
    cd "aardvark-dns-$pkgver"
    make PREFIX=/usr DESTDIR="$pkgdir" install
}
