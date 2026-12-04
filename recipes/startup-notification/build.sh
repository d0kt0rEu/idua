# startup-notification 0.12, as in BLFS (page startup-notification)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/startup-notification-0.12.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --disable-static &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    install -v -m644 -D doc/startup-notification.txt "$pkgdir"/usr/share/doc/startup-notification-0.12/startup-notification.txt
}
