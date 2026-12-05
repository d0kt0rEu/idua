# nss 3.126, as in BLFS (page nss)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/nss-3.126.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/nss-standalone-1.patch" &&

    cd nss &&

    make BUILD_OPT=1                      \
      NSPR_INCLUDE_DIR=/usr/include/nspr  \
      USE_SYSTEM_ZLIB=1                   \
      ZLIB_LIBS=-lz                       \
      NSS_ENABLE_WERROR=0                 \
      NSS_USE_SYSTEM_SQLITE=1             \
      $([ $(uname -m) = x86_64 ] && echo USE_64=1)
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    cd ../dist
    mkdir -p "$pkgdir"/usr/lib
    install -v -m755 Linux*/lib/*.so "$pkgdir"/usr/lib
    rm -v "$pkgdir"/usr/lib/libnssckbi.so   # p11-kit provides it (its trust module)
    mkdir -p "$pkgdir"/usr/lib
    install -v -m644 Linux*/lib/*.chk "$pkgdir"/usr/lib
    install -v -m755 -d "$pkgdir"/usr/include/nss
    mkdir -p "$pkgdir/usr/include"
    cp -v -RL {public,private}/nss/* "$pkgdir"/usr/include/nss
    mkdir -p "$pkgdir"/usr/bin
    install -v -m755 Linux*/bin/{certutil,nss-config,pk12util} "$pkgdir"/usr/bin
    mkdir -p "$pkgdir"/usr/lib/pkgconfig
    install -v -m644 Linux*/lib/pkgconfig/nss.pc "$pkgdir"/usr/lib/pkgconfig
}
