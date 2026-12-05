# net-tools 2.10, as in BLFS (page net-tools)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/net-tools-2.10.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    export BINDIR='/usr/bin' SBINDIR='/usr/bin' &&
    yes "" | make config                        &&
    sed -e /ROM/s/1/0/  \
        -e /X25/s/1/0/  \
        -e /ROSE/s/1/0/ \
        -i config.h                             &&
    make DESTDIR=$PWD/install -j1 install       &&
    rm    install/usr/bin/{nis,yp}domainname    &&
    rm    install/usr/bin/{hostname,dnsdomainname,domainname,ifconfig} &&
    rm -r install/usr/share/man/man1            &&
    rm    install/usr/share/man/man8/ifconfig.8 &&
    unset BINDIR SBINDIR
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    chown -R root:root install
    cp -a install/* "$pkgdir"/
}
