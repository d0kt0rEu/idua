# lynx 2.9.3, as in BLFS (page lynx)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/lynx2.9.3.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr           \
                --sysconfdir=/etc/lynx  \
                --with-zlib             \
                --with-bzlib            \
                --with-ssl              \
                --with-screen=ncursesw  \
                --enable-ipv6           \
                --enable-locale-charset \
                --enable-nls            \
                --datadir=/usr/share/doc/lynx-2.9.3 &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install-full
    chgrp -v -R root "$pkgdir"/usr/share/doc/lynx-2.9.3/lynx_doc
}
