# mupdf 1.26.12, as in BLFS (page mupdf)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/mupdf-1.26.12-source.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    cat > user.make << EOF &&
USE_SYSTEM_BROTLI := yes
USE_SYSTEM_FREETYPE := yes
USE_SYSTEM_HARFBUZZ := yes
USE_SYSTEM_JBIG2DEC := no
USE_SYSTEM_JPEGXR := no # not used without HAVE_JPEGXR
USE_SYSTEM_LCMS2 := no # lcms2mt is strongly preferred
USE_SYSTEM_LIBJPEG := yes
USE_SYSTEM_MUJS := no # build needs source anyway
USE_SYSTEM_OPENJPEG := yes
USE_SYSTEM_ZLIB := yes
USE_SYSTEM_GLUT := yes
USE_SYSTEM_CURL := yes
USE_SYSTEM_GUMBO := no
EOF

    export XCFLAGS=-fPIC                      &&
    make build=release shared=yes verbose=yes &&
    unset XCFLAGS
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" prefix=/usr shared=yes docdir=/usr/share/doc/mupdf-1.26.12 install
    ln -sfv libmupdf.so.26.12 "$pkgdir"/usr/lib/libmupdf.so.26
    ln -sfv libmupdf.so.26 "$pkgdir"/usr/lib/libmupdf.so
    chmod 755 "$pkgdir"/usr/lib/libmupdf.so.26.12
    ln -sfv mupdf-x11 "$pkgdir"/usr/bin/mupdf
}
