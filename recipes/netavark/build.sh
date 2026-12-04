# netavark 2.1.0: cargo from the vendored crates; protoc (protobuf) for its
# DHCP proxy's gRPC code. Installed where podman looks: /usr/libexec/podman.
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/netavark-$pkgver.tar.gz"
    cd "netavark-$pkgver"
    tar -xf "$SOURCES/netavark-v$pkgver-vendor.tar.gz"
    mkdir -p .cargo
    printf '[source.crates-io]\nreplace-with = "vendored-sources"\n\n[source.vendored-sources]\ndirectory = "vendor"\n' > .cargo/config.toml
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home} CARGO_NET_OFFLINE=true
    make PREFIX=/usr build
}
package() {
    cd "netavark-$pkgver"
    make PREFIX=/usr DESTDIR="$pkgdir" install.netavark install.systemd
}
