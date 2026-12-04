# pciutils 3.15.0, as in BLFS (page pciutils)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/pciutils-3.15.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -r '/INSTALL/{/PCI_IDS|update-pciids /d; s/update-pciids.8//}' \
        -i Makefile
    make PREFIX=/usr                \
         SHAREDIR=/usr/share/hwdata \
         SHARED=yes
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" PREFIX=/usr SHAREDIR=/usr/share/hwdata SHARED=yes install install-lib
    chmod -v 755 "$pkgdir"/usr/lib/libpci.so
}
