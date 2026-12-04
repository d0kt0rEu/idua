# bind-utils 9.20.27, as in BLFS (page bind-utils)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/bind-9.20.27.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr --sysconfdir=/etc &&
    make -C lib/isc      &&
    make -C lib/dns      &&
    make -C lib/ns       &&
    make -C lib/isccfg   &&
    make -C lib/isccc    &&
    make -C bin/dig      &&
    make -C bin/nsupdate &&
    make -C bin/rndc     &&
    make -C doc
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" -C lib/isc install
    make DESTDIR="$pkgdir" -C lib/dns install
    make DESTDIR="$pkgdir" -C lib/ns install
    make DESTDIR="$pkgdir" -C lib/isccfg install
    make DESTDIR="$pkgdir" -C lib/isccc install
    make DESTDIR="$pkgdir" -C bin/dig install
    make DESTDIR="$pkgdir" -C bin/nsupdate install
    make DESTDIR="$pkgdir" -C bin/rndc install
    mkdir -p "$pkgdir"/usr/share/man/man1
    cp -v doc/man/{dig.1,host.1,nslookup.1,nsupdate.1} "$pkgdir"/usr/share/man/man1
    mkdir -p "$pkgdir"/usr/share/man/man8
    cp -v doc/man/rndc.8 "$pkgdir"/usr/share/man/man8
}
