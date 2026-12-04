# ffmpeg 9.0.1, as in BLFS (page ffmpeg), without --enable-nonfree and fdk-aac: a nonfree
# build can't be redistributed. GnuTLS instead of OpenSSL for HTTPS. FATE tests left out (need a download).
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/ffmpeg-9.0.1.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/ffmpeg-9.0.1-chromium_method-1.patch"
    ./configure --prefix=/usr        \
                --enable-gpl         \
                --enable-version3    \
                --disable-static     \
                --enable-shared      \
                --disable-debug      \
                --enable-libaom      \
                --enable-libass      \
                --enable-libfreetype \
                --enable-libmp3lame  \
                --enable-libopus     \
                --enable-libvorbis   \
                --enable-libvpx      \
                --enable-libx264     \
                --enable-libx265     \
                --enable-gnutls      \
                --enable-libdav1d    \
                --enable-libsvtav1   \
                --ignore-tests=enhanced-flv-av1,enhanced-flv-multitrack \
                --docdir=/usr/share/doc/ffmpeg-9.0.1 &&

    make &&

    gcc tools/qt-faststart.c -o tools/qt-faststart
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir"/usr/bin
    install -v -m755 tools/qt-faststart "$pkgdir"/usr/bin
    install -v -m755 -d "$pkgdir"/usr/share/doc/ffmpeg-9.0.1
    mkdir -p "$pkgdir/usr/share/doc"
    install -v -m644 doc/*.txt "$pkgdir"/usr/share/doc/ffmpeg-9.0.1
}
