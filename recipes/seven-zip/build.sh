# seven-zip 26.02, as in BLFS (page seven-zip)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/7zip-26.02.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i 's/-Werror //g' CPP/7zip/7zip_gcc.mak
    (for i in Bundles/{Alone,Alone7z,Format7zF,SFXCon} UI/Console; do
        make -C CPP/7zip/$i -f ../../cmpl_gcc.mak || exit
    done)
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    install -vDm755 CPP/7zip/Bundles/Alone{/b/g/7za,7z/b/g/7zr} CPP/7zip/Bundles/Format7zF/b/g/7z.so CPP/7zip/UI/Console/b/g/7z -t "$pkgdir"/usr/lib/7zip/
    mkdir -p "$pkgdir/usr/lib/7zip"
    install -vm755 CPP/7zip/Bundles/SFXCon/b/g/7zCon "$pkgdir"/usr/lib/7zip/7zCon.sfx
    (for i in 7z 7za 7zr; do
    mkdir -p "$pkgdir/usr/bin"
    cat > "$pkgdir"/usr/bin/$i << EOF || exit
#!/bin/sh
exec /usr/lib/7zip/$i "\$@"
EOF
    chmod 755 "$pkgdir"/usr/bin/$i || exit
    done)
    mkdir -p "$pkgdir/usr/share/doc"
    cp -rv DOC -T "$pkgdir"/usr/share/doc/7zip-26.02
}
