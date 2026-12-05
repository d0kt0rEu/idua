# bluez 5.87, as in BLFS (page bluez)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/bluez-5.87.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr         \
                --sysconfdir=/etc     \
                --localstatedir=/var  \
                --enable-library      &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir"/usr/sbin
    ln -svf ../libexec/bluetooth/bluetoothd "$pkgdir"/usr/sbin
    install -v -dm555 "$pkgdir"/etc/bluetooth
    mkdir -p "$pkgdir/etc/bluetooth"
    install -v -m644 src/main.conf "$pkgdir"/etc/bluetooth/main.conf
}
