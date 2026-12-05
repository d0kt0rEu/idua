# mesa 26.1.7, as in BLFS (page mesa)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/mesa-26.1.7.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    # The Rust crates of the Rust drivers (NVK, rusticl) come with the recipe's
    # sources: meson takes them from packagecache instead of crates.io, which
    # an offline build can't reach
    mkdir -p subprojects/packagecache
    for w in subprojects/*-rs.wrap; do
        cp "$SOURCES/$(sed -n 's/^source_filename = //p' "$w")" subprojects/packagecache/
    done
    mkdir build &&
    cd    build &&

    # glvnd (Idua, not BLFS): libglvnd dispatches GL, so NVIDIA's driver can sit beside Mesa
    meson setup ..                 \
          --prefix=$XORG_PREFIX    \
          --buildtype=release      \
          -D platforms=x11,wayland \
          -D gallium-drivers=auto  \
          -D vulkan-drivers=auto   \
          -D valgrind=disabled     \
          -D video-codecs=all      \
          -D libunwind=disabled    \
          -D glvnd=enabled         &&

    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
