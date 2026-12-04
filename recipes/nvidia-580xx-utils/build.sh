# nvidia-580xx-utils 580.196.11
# shellcheck shell=bash disable=SC2154,SC1091
source "$srcdir/nvidia-manifest.sh"
build() {
    sh "$SOURCES/NVIDIA-Linux-x86_64-$pkgver.run" --extract-only --target run
    tar -xf "$SOURCES/nvidia-modprobe-$pkgver.tar.bz2"
    make -C "nvidia-modprobe-$pkgver" PREFIX=/usr DO_STRIP= NV_VERBOSE=1
}
package() {
    nv_install_manifest run
    make -C "nvidia-modprobe-$pkgver" PREFIX=/usr DESTDIR="$pkgdir" install
    chmod 4755 "$pkgdir/usr/bin/nvidia-modprobe"     # makes /dev/nvidia* for users
    cp -R --no-preserve=mode,ownership "$srcdir/files/." "$pkgdir/"
    chmod -R u=rwX,go=rX "$pkgdir/usr/lib/modprobe.d" "$pkgdir/usr/lib/modules-load.d" "$pkgdir/usr/lib/udev"
    install -Dm644 run/LICENSE "$pkgdir/usr/share/licenses/nvidia-580xx-utils/LICENSE"
    install -Dm644 run/supported-gpus/supported-gpus.json "$pkgdir/usr/share/nvidia/supported-gpus.json"
}
