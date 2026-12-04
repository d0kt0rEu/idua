# nvidia-open 620.85.02: kernel-open/*.ko into the kernel's extramodules
# shellcheck shell=bash disable=SC2154,SC2164
# The kernel the build root has headers for (linux-headers)
nv_kver() {
    local b
    for b in /usr/lib/modules/*/build/Makefile; do
        [ -f "$b" ] && { b=${b%/build/Makefile}; echo "${b##*/}"; return; }
    done
    echo "no kernel headers in /usr/lib/modules/*/build (linux-headers)" >&2
    return 1
}

build() {
    local k
    k=$(nv_kver)
    tar -xf "$SOURCES/NVIDIA-kernel-module-source-$pkgver.tar.xz"
    cd "NVIDIA-kernel-module-source-$pkgver"
    make modules SYSSRC="/usr/lib/modules/$k/build" SYSOUT="/usr/lib/modules/$k/build" \
         TARGET_ARCH=x86_64 IGNORE_CC_MISMATCH=yes NV_VERBOSE=1
}
package() {
    local k
    k=$(nv_kver)
    cd "NVIDIA-kernel-module-source-$pkgver"
    install -Dm644 -t "$pkgdir/usr/lib/modules/$k/extramodules" kernel-open/*.ko
    install -Dm644 COPYING "$pkgdir/usr/share/licenses/nvidia-open/COPYING"
}

post_install() {
    local k
    for k in /usr/lib/modules/*/extramodules/nvidia.ko; do
        [ -e "$k" ] && depmod "$(basename "$(dirname "$(dirname "$k")")")"
    done
}
