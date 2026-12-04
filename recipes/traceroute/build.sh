# traceroute 2.1.6, as in BLFS (page traceroute)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/traceroute-2.1.6.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" prefix=/usr install
    ln -sv -f traceroute "$pkgdir"/usr/bin/traceroute6
    ln -sv -f traceroute.8 "$pkgdir"/usr/share/man/man8/traceroute6.8
    rm -fv "$pkgdir"/usr/share/man/man1/traceroute.1
}
