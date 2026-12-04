# docbook-xsl 1.79.2, as in BLFS (page docbook-xsl)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/docbook-xsl-nons-1.79.2.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/docbook-xsl-nons-1.79.2-stack_fix-1.patch"
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    install -v -m755 -d "$pkgdir"/usr/share/xml/docbook/xsl-stylesheets-nons-1.79.2
    mkdir -p "$pkgdir"/usr/share/xml/docbook/xsl-stylesheets-nons-1.79.2
    cp -v -R VERSION assembly common eclipse epub epub3 extensions fo highlighting html htmlhelp images javahelp lib manpages params profiling roundtrip slides template tests tools webhelp website xhtml xhtml-1_1 xhtml5 "$pkgdir"/usr/share/xml/docbook/xsl-stylesheets-nons-1.79.2
    ln -svf VERSION "$pkgdir"/usr/share/xml/docbook/xsl-stylesheets-nons-1.79.2/VERSION.xsl
    install -v -m644 -D README "$pkgdir"/usr/share/doc/docbook-xsl-nons-1.79.2/README.txt
    mkdir -p "$pkgdir"/usr/share/doc/docbook-xsl-nons-1.79.2
    install -v -m644 RELEASE-NOTES* NEWS* "$pkgdir"/usr/share/doc/docbook-xsl-nons-1.79.2
}

# BLFS's "Configuring" section: the stylesheets in the system's XML catalog
post_install() {
    [ -e /etc/xml/catalog ] || { install -d -m755 /etc/xml; xmlcatalog --noout --create /etc/xml/catalog; }
    local d=/usr/share/xml/docbook/xsl-stylesheets-nons-1.79.2 u
    for u in http://cdn.docbook.org/release/xsl-nons/1.79.2 http://cdn.docbook.org/release/xsl-nons/current http://docbook.sourceforge.net/release/xsl/current; do
        xmlcatalog --noout --add "rewriteSystem" "$u" "$d" /etc/xml/catalog
        xmlcatalog --noout --add "rewriteURI" "$u" "$d" /etc/xml/catalog
    done
}
