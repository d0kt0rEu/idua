# lvm2 2.03.42, as in BLFS (page lvm2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/LVM2.2.03.42.tgz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    PATH+=:/usr/sbin                \
    ./configure --prefix=/usr       \
                --enable-cmdlib     \
                --enable-pkgconfig  \
                --enable-udev_sync  &&
    env -u SOURCES make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    env -u SOURCES make DESTDIR="$pkgdir" install
    env -u SOURCES make DESTDIR="$pkgdir" install_systemd_units
}
