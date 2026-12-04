# zsh 5.9.2, as in BLFS (page zsh)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/zsh-5.9.2.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -e 's|/etc/z|/etc/zsh/z|g' \
        -i Doc/*.*
    ./configure --prefix=/usr            \
                --sysconfdir=/etc/zsh    \
                --enable-etcdir=/etc/zsh \
                --enable-cap             \
                --enable-gdbm            \
                --enable-pcre            &&
    make                                 &&

    makeinfo  Doc/zsh.texi --html      -o Doc/html &&
    makeinfo  Doc/zsh.texi --plaintext -o zsh.txt  &&
    makeinfo  Doc/zsh.texi --html --no-split --no-headers -o zsh.html
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    make DESTDIR="$pkgdir" infodir=/usr/share/info install.info
    make DESTDIR="$pkgdir" htmldir=/usr/share/doc/zsh-5.9.2/html install.html
    mkdir -p "$pkgdir"/usr/share/doc/zsh-5.9.2
    install -v -m644 zsh.{html,txt} Etc/FAQ "$pkgdir"/usr/share/doc/zsh-5.9.2
}
