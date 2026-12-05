# xwayland 24.1.13, as in BLFS (page xwayland)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/xwayland-24.1.13.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/install_man/,$d' meson.build &&

    mkdir build &&
    cd    build &&

    meson setup ..              \
          --prefix=$XORG_PREFIX \
          --buildtype=release   \
          -D xkb_output_dir=/var/lib/xkb \
          -D xdmcp=false        &&   # (Idua) remote X logins: no use under Wayland, and no libXdmcp
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
