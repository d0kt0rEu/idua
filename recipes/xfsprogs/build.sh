# xfsprogs 7.1.1, as in BLFS (page xfsprogs)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/xfsprogs-7.1.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make DEBUG=-DNDEBUG     \
         INSTALL_USER=root  \
         INSTALL_GROUP=root \
         LOCAL_CONFIGURE_OPTIONS="--localstatedir=/var"
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" PKG_DOC_DIR=/usr/share/doc/xfsprogs-7.1.1 install
    make DESTDIR="$pkgdir" PKG_DOC_DIR=/usr/share/doc/xfsprogs-7.1.1 install-dev
    rm -rfv "$pkgdir"/usr/lib/libhandle.{a,la}
}
