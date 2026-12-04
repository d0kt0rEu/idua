# fuse3 3.18.2, as in BLFS (page fuse3)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/fuse-3.18.2.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/^udev/,$ s/^/#/' util/meson.build &&

    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr --buildtype=release .. &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    chmod u+s "$pkgdir"/usr/bin/fusermount3
    cd ..
    mkdir -p "$pkgdir/usr/share/doc"
    cp -Rv doc/html -T "$pkgdir"/usr/share/doc/fuse-3.18.2
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/{README.NFS,kernel.txt} "$pkgdir"/usr/share/doc/fuse-3.18.2
}
