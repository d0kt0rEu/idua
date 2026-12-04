# cargo-c 0.10.24, as in BLFS (page cargo-c)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/cargo-c-0.10.24.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    curl -fLO https://github.com/lu-zero/cargo-c/releases/download/v0.10.24/Cargo.lock
    export LIBSSH2_SYS_USE_PKG_CONFIG=1    &&
    export LIBSQLITE3_SYS_USE_PKG_CONFIG=1 &&

    cargo build --release
    unset LIB{SSH2,SQLITE3}_SYS_USE_PKG_CONFIG
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -p "$pkgdir"/usr/bin/
    install -vm755 target/release/cargo-{capi,cbuild,cinstall,ctest} "$pkgdir"/usr/bin/
}
