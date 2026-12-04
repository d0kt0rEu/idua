# libssh2 1.11.1, as in BLFS (page libssh2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libssh2-1.11.1.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/libssh2-1.11.1-security_fixes-1.patch"
    ./configure --prefix=/usr          \
                --disable-docker-tests \
                --disable-static       &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
