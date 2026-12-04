# linux-pam 1.7.2, as in BLFS (page linux-pam)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/Linux-PAM-1.7.2.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -e "s/'elinks'/'lynx'/"                       \
        -e "s/'-no-numbering', '-no-references'/      \
              '-force-html', '-nonumbers', '-stdin'/" \
        -i meson.build
    mkdir build &&
    cd    build &&

    meson setup ..        \
      --prefix=/usr       \
      --buildtype=release \
      -D docdir=/usr/share/doc/Linux-PAM-1.7.2 &&

    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    install -v -m755 -d "$pkgdir"/etc/pam.d
    mkdir -p "$pkgdir/etc/pam.d"
    cat > "$pkgdir"/etc/pam.d/other << "EOF"
auth     required       pam_deny.so
account  required       pam_deny.so
password required       pam_deny.so
session  required       pam_deny.so
EOF
    rm -fv "$pkgdir"/etc/pam.d/other
    DESTDIR="$pkgdir" ninja install
    chmod -v 4755 "$pkgdir"/usr/sbin/unix_chkpwd
}
