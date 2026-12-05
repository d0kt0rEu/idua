# pulseaudio 17.0, as in BLFS (page pulseaudio)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/pulseaudio-17.0.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr       \
                --buildtype=release \
                -D database=gdbm    \
                -D doxygen=false    \
                -D bluez5=disabled  \
                -D tests=false      \
                -D man=false        \
                ..                  &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    rm "$pkgdir"/usr/share/dbus-1/system.d/pulseaudio-system.conf
}
