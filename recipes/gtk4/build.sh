# gtk4 4.22.4, as in BLFS (page gtk4)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gtk-4.22.4.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr            \
                --buildtype=release      \
                -D broadway-backend=true \
                -D introspection=enabled \
                -D vulkan=enabled        \
                .. &&
    ninja
    env -u{GALLIUM_DRIVER,MESA_LOADER_DRIVER_OVERRIDE}          \
        LIBGL_ALWAYS_SOFTWARE=1 VK_LOADER_DRIVERS_SELECT='lvp*' \
        dbus-run-session meson test --setup x11                 \
                                    --no-suite=headless
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
