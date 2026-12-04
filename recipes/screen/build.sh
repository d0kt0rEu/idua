# screen 5.0.2, as in BLFS (page screen)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/screen-5.0.2.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr                   \
                --infodir=/usr/share/info       \
                --mandir=/usr/share/man         \
                --disable-pam                   \
                --enable-socket-dir=/run/screen \
                --with-pty-group=5              \
                --with-system_screenrc=/etc/screenrc &&

    sed -i -e "s%/usr/local/etc/screenrc%/etc/screenrc%" {etc,doc}/* &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir"/etc/screenrc
    install -m 644 etc/etcscreenrc "$pkgdir"/etc/screenrc
}
