# whois 5.6.6, as in BLFS (page whois)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/whois-5.6.6.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" prefix=/usr install-whois
    make DESTDIR="$pkgdir" prefix=/usr install-mkpasswd
    make DESTDIR="$pkgdir" prefix=/usr install-pos
}
