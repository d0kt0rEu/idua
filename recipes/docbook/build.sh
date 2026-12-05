# docbook 4.5, as in BLFS (page DocBook)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    # a zip with no top folder (BLFS unzips it into one)
    mkdir docbook-xml-4.5
    cd docbook-xml-4.5
    python3 -m zipfile -e "$SOURCES/docbook-xml-4.5.zip" .
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    install -v -d -m755 "$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5
    install -v -d -m755 "$pkgdir"/etc/xml
    mkdir -p "$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5
    cp -v -af --no-preserve=ownership catalog.xml docbook.cat *.dtd ent/ *.mod "$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5
    xmlcatalog --noout --add "rewriteSystem" "http://www.oasis-open.org/docbook/xml/4.5" "file:///usr/share/xml/docbook/xml-dtd-4.5" "$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5/catalog.xml
    xmlcatalog --noout --add "rewriteURI" "http://www.oasis-open.org/docbook/xml/4.5" "file:///usr/share/xml/docbook/xml-dtd-4.5" "$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5/catalog.xml
    # BLFS "Configuration": documents written for older DocBook versions (xdg-utils
    # uses 4.1.2) get the 4.5 DTD too, instead of trying to download theirs
    local v c="$pkgdir"/usr/share/xml/docbook/xml-dtd-4.5/catalog.xml
    for v in 4.1.2 4.2 4.3 4.4; do
        xmlcatalog --noout --add "public" "-//OASIS//DTD DocBook XML V$v//EN" "http://www.oasis-open.org/docbook/xml/$v/docbookx.dtd" "$c"
        xmlcatalog --noout --add "rewriteSystem" "http://www.oasis-open.org/docbook/xml/$v" "file:///usr/share/xml/docbook/xml-dtd-4.5" "$c"
        xmlcatalog --noout --add "rewriteURI" "http://www.oasis-open.org/docbook/xml/$v" "file:///usr/share/xml/docbook/xml-dtd-4.5" "$c"
    done
}

post_install() {
    # The system's XML catalog: shared by every DocBook package
    [ -e /etc/xml/catalog ] || { install -d -m755 /etc/xml; xmlcatalog --noout --create /etc/xml/catalog; }
    xmlcatalog --noout --add "delegatePublic"                        "-//OASIS//ENTITIES DocBook XML"                             "file:///usr/share/xml/docbook/xml-dtd-4.5/catalog.xml"      /etc/xml/catalog
    xmlcatalog --noout --add "delegatePublic"                        "-//OASIS//DTD DocBook XML"                                  "file:///usr/share/xml/docbook/xml-dtd-4.5/catalog.xml"      /etc/xml/catalog
    xmlcatalog --noout --add "delegateSystem"                        "http://www.oasis-open.org/docbook/"                         "file:///usr/share/xml/docbook/xml-dtd-4.5/catalog.xml"      /etc/xml/catalog
    xmlcatalog --noout --add "delegateURI"                           "http://www.oasis-open.org/docbook/"                         "file:///usr/share/xml/docbook/xml-dtd-4.5/catalog.xml"      /etc/xml/catalog
}
