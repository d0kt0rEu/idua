# flatpak 1.19.4
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/flatpak-$pkgver.tar.xz"
    cd "flatpak-$pkgver"
    meson setup build --prefix=/usr --buildtype=release      \
          -D system_bubblewrap=bwrap -D system_dbus_proxy=xdg-dbus-proxy \
          -D dconf=disabled -D malcontent=disabled -D wayland_security_context=disabled \
          -D gtkdoc=disabled -D docbook_docs=disabled -D man=disabled -D tests=false
    ninja -C build
}
package() {
    cd "flatpak-$pkgver"
    DESTDIR="$pkgdir" ninja -C build install
}
post_install() {
    # Flatpak runs its system helper as this user
    getent group flatpak >/dev/null || groupadd -r flatpak
    getent passwd flatpak >/dev/null || useradd -r -g flatpak -d / -s /usr/bin/false -c "Flatpak system helper" flatpak
    # Flathub, where nearly every app is
    flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
}
