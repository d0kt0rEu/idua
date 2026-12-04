# limine: the x86-64 UEFI port only (BIOS-only PCs aren't a target)
# shellcheck shell=bash disable=SC2154
build() {
    tar -xf "$SOURCES/limine-$pkgver.tar.xz"
    cd "limine-$pkgver" || return
    # An empty TOOLCHAIN_FOR_TARGET means plain gcc, ld, objcopy: Idua's own
    # toolchain (the default looks for clang and ld.lld).
    TOOLCHAIN_FOR_TARGET='' ./configure --prefix=/usr --enable-uefi-x86-64
    make
}

package() {
    cd "limine-$pkgver" || return
    make DESTDIR="$pkgdir" install
}
