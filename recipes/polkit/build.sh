# polkit 127, as in BLFS (page polkit)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/polkit-127.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup ..                   \
          --prefix=/usr              \
          --buildtype=release        \
          -D man=false               \
          -D session_tracking=logind \
          -D tests=false
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    getent group polkitd >/dev/null || groupadd -fg 27 polkitd
    getent passwd polkitd >/dev/null || useradd -c "PolicyKit Daemon Owner" -d /etc/polkit-1 -u 27          -g polkitd -s /bin/false polkitd
    DESTDIR="$pkgdir" ninja install
}

post_install() {
    getent group polkitd >/dev/null || groupadd -fg 27 polkitd
    getent passwd polkitd >/dev/null || useradd -c "PolicyKit Daemon Owner" -d /etc/polkit-1 -u 27          -g polkitd -s /bin/false polkitd
}
