# podman 6.2.1: upstream's build tags (found by its hack/*_tag.sh: systemd,
# seccomp, SQLite, ...), the binary plus rootlessport and quadlet, systemd
# units and shell completions. No man pages: they need go-md2man, which
# upstream builds from the network.
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/podman-$pkgver.tar.gz"
    cd "podman-$pkgver"
    export GOFLAGS="-buildvcs=false -mod=vendor" GOTOOLCHAIN=local GOPROXY=off
    make PREFIX=/usr podman rootlessport quadlet
}
package() {
    cd "podman-$pkgver"
    export GOFLAGS="-buildvcs=false -mod=vendor" GOTOOLCHAIN=local GOPROXY=off
    make PREFIX=/usr DESTDIR="$pkgdir" install.bin install.systemd install.completions
}
