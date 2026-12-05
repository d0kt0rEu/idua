# lua 5.4.8, as in BLFS (page lua)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/lua-5.4.8.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    cat > lua.pc << "EOF"
V=5.4
R=5.4.8

prefix=/usr
INSTALL_BIN=${prefix}/bin
INSTALL_INC=${prefix}/include
INSTALL_LIB=${prefix}/lib
INSTALL_MAN=${prefix}/share/man/man1
INSTALL_LMOD=${prefix}/share/lua/${V}
INSTALL_CMOD=${prefix}/lib/lua/${V}
exec_prefix=${prefix}
libdir=${exec_prefix}/lib
includedir=${prefix}/include

Name: Lua
Description: An Extensible Extension Language
Version: ${R}
Requires:
Libs: -L${libdir} -llua -lm -ldl
Cflags: -I${includedir}
EOF
    patch -Np1 -i "$SOURCES/lua-5.4.8-shared_library-1.patch" &&
    make linux
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    # lua's Makefile has no DESTDIR: the prefix itself points into the package
    make INSTALL_TOP="$pkgdir"/usr INSTALL_DATA="cp -d" INSTALL_MAN="$pkgdir"/usr/share/man/man1 TO_LIB="liblua.so liblua.so.5.4 liblua.so.5.4.8" install
    mkdir -pv "$pkgdir"/usr/share/doc/lua-5.4.8
    mkdir -p "$pkgdir/usr/share/doc"
    cp -v doc/*.{html,css,gif,png} "$pkgdir"/usr/share/doc/lua-5.4.8
    install -v -m644 -D lua.pc "$pkgdir"/usr/lib/pkgconfig/lua.pc
}
