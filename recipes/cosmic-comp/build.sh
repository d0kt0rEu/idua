# cosmic-comp 1.12.0, as Alpine builds it
# shellcheck shell=bash disable=SC2154,SC2164
_dir=cosmic-comp-epoch-1.12.0
_top=$PWD   # the work folder: install-recipe.sh starts each step there

# cosmic-comp's locked libdisplay-info-sys wants libdisplay-info < 0.4; the
# system has 0.4.0. A static 0.3.0 in the work folder comes first on
# pkg-config's path, so it is linked in and the system library stays alone.
_di() {
    export PKG_CONFIG_PATH="$_top/di/lib/pkgconfig"
    export SYSTEM_DEPS_LIBDISPLAY_INFO_LINK=static   # (system-deps: the .a, never the .so)
    [ -e "$_top/di/lib/libdisplay-info.a" ] && return
    tar -xf "$SOURCES/libdisplay-info-0.3.0.tar.xz" -C "$_top"
    meson setup "$_top/di-build" "$_top/libdisplay-info-0.3.0" --prefix="$_top/di" \
        --libdir=lib --buildtype=release --default-library=static
    ninja -C "$_top/di-build" install
}

build() {
    _di
    tar -xf "$SOURCES/cosmic-comp-$pkgver.tar.gz"
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    # upstream's release profile links with fat LTO: many minutes on one
    # core for a few percent; thin LTO links in parallel
    export CARGO_PROFILE_RELEASE_LTO=thin
    cargo build --release --locked
    # the system's 0.4 must not have been linked in place of the static 0.3
    if readelf -d target/release/cosmic-comp | grep -q 'libdisplay-info'; then
        echo "cosmic-comp links the system's libdisplay-info, not the static 0.3" >&2
        return 1
    fi
}

package() {
    _di
    cd "$_dir"
    export CARGO_HOME=${CARGO_HOME:-$PWD/.cargo-home}
    just rootdir="$pkgdir" install
}
