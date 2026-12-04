# lm_sensors 3-6-2, as in BLFS (page lm_sensors)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/lm-sensors-3-6-2.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make PREFIX=/usr        \
         BUILD_STATIC_LIB=0 \
         MANDIR=/usr/share/man
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" PREFIX=/usr BUILD_STATIC_LIB=0 MANDIR=/usr/share/man install
    install -v -m755 -d "$pkgdir"/usr/share/doc/lm-sensors-3-6-2
    mkdir -p "$pkgdir"/usr/share/doc/lm-sensors-3-6-2
    cp -rv README INSTALL doc/* "$pkgdir"/usr/share/doc/lm-sensors-3-6-2
}
