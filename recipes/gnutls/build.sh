# gnutls 3.8.13, as in BLFS (page gnutls)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/gnutls-3.8.13.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr \
                --docdir=/usr/share/doc/gnutls-3.8.13 \
                --with-default-trust-store-pkcs11="pkcs11:" \
                --with-included-unistring &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
