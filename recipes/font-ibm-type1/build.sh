# font-ibm-type1 1.0.4, as in BLFS (xorg7-font)
# shellcheck shell=bash disable=SC2154,SC2164

XORG_PREFIX=/usr
XORG_CONFIG="--prefix=/usr --sysconfdir=/etc --localstatedir=/var --disable-static"

build() {
    tar -xf "$SOURCES/font-ibm-type1-1.0.4.tar.xz"
    cd font-ibm-type1-1.0.4
    docdir="--docdir=$XORG_PREFIX/share/doc/font-ibm-type1-1.0.4"
    ./configure $XORG_CONFIG $docdir
    make
}

package() {
    cd font-ibm-type1-1.0.4
    make DESTDIR="$pkgdir" install
    # fonts.dir and fonts.scale index a whole folder that several font
    # packages share (Type1): made on the system instead, by post_install
    find "$pkgdir"/usr/share/fonts \( -name fonts.dir -o -name fonts.scale \) -delete
}

post_install() {
    local d
    for d in /usr/share/fonts/X11/*/; do
        [ "$d" = /usr/share/fonts/X11/encodings/ ] && continue
        mkfontscale "$d" && mkfontdir "$d"
    done
}
