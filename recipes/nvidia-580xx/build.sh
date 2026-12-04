# nvidia-580xx 580.196.11: the closed modules from the .run's kernel/ folder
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
    sh "$SOURCES/NVIDIA-Linux-x86_64-$pkgver.run" --extract-only --target run
    cd run/kernel
    make modules SYSSRC="/usr/lib/modules/$k/build" SYSOUT="/usr/lib/modules/$k/build" \
         TARGET_ARCH=x86_64 IGNORE_CC_MISMATCH=yes NV_VERBOSE=1
}
package() {
    local k
    k=$(nv_kver)
    install -Dm644 -t "$pkgdir/usr/lib/modules/$k/extramodules" run/kernel/*.ko
    install -Dm644 run/LICENSE "$pkgdir/usr/share/licenses/nvidia-580xx/LICENSE"
}

post_install() {
    local k
    for k in /usr/lib/modules/*/extramodules/nvidia.ko; do
        [ -e "$k" ] && depmod "$(basename "$(dirname "$(dirname "$k")")")"
    done
}
