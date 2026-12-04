# nodejs 24.19.0, as in BLFS (page nodejs)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/node-v24.19.0.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr          \
                --shared-brotli        \
                --shared-cares         \
                --shared-libuv         \
                --shared-nghttp2       \
                --shared-openssl       \
                --shared-simdutf       \
                --shared-zlib          \
                --with-intl=system-icu &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    ln -sf node "$pkgdir"/usr/share/doc/node-24.19.0
}
