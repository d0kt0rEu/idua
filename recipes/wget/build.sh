# wget 1.25.0, as in BLFS (page wget)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/wget-1.25.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    NEW_LINE='#if !defined OPENSSL_NO_SSL3_METHOD '
    NEW_LINE+='&& OPENSSL_VERSION_NUMBER < 0x40000000L'

    sed -i "/SSL3/c $NEW_LINE" src/openssl.c

    unset NEW_LINE
    ./configure --prefix=/usr      \
                --sysconfdir=/etc  \
                --with-ssl=openssl &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
