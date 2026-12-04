# qemu 11.1.1, as in BLFS (page qemu)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/qemu-11.1.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    if [ $(uname -m) = i686 ]; then
       QEMU_ARCH=i386-softmmu
    else
       QEMU_ARCH=x86_64-softmmu
    fi


    mkdir -vp build &&
    cd        build &&

    ../configure --prefix=/usr            \
                 --sysconfdir=/etc        \
                 --localstatedir=/var     \
                 --target-list=$QEMU_ARCH \
                 --audio-drv-list=alsa    \
                 --disable-download       \
                 --disable-pa             \
                 --enable-slirp           \
                 --docdir=/usr/share/doc/qemu-11.1.1 &&

    unset QEMU_ARCH &&

    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    chgrp kvm "$pkgdir"/usr/libexec/qemu-bridge-helper
    chmod 4750 "$pkgdir"/usr/libexec/qemu-bridge-helper
    ln -sv qemu-system-`uname -m` "$pkgdir"/usr/bin/qemu
}
