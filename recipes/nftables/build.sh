# nftables 0, as in BLFS (page nftables)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/nftables-.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr     \
                --sbindir=/sbin   \
                --sysconfdir=/etc \
                --with-json       \
                --with-python-bin=/usr/bin/python3 &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir/"
    mv "$pkgdir"/usr/lib/libnftables.so.* "$pkgdir"/lib
    ln -sfv ../../lib/$(readlink /usr/lib/libnftables.so) "$pkgdir"/usr/lib/libnftables.so
}
