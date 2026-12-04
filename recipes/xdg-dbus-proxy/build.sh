# xdg-dbus-proxy 0.1.9
# shellcheck shell=bash disable=SC2154,SC2164
build() {
    tar -xf "$SOURCES/xdg-dbus-proxy-$pkgver.tar.xz"
    cd "xdg-dbus-proxy-$pkgver"
    meson setup build --prefix=/usr --buildtype=release -D man=disabled
    ninja -C build
}
package() {
    cd "xdg-dbus-proxy-$pkgver"
    DESTDIR="$pkgdir" ninja -C build install
}
