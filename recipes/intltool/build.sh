# intltool 0.51.0, as in BLFS (page intltool)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/intltool-0.51.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i 's:\\\${:\\\$\\{:' intltool-update.in
    ./configure --prefix=/usr &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -m644 -D doc/I18N-HOWTO -t "$pkgdir"/usr/share/doc/intltool-0.51.0
}
