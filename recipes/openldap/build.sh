# openldap 2.7.0, as in BLFS (page openldap)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/openldap-2.7.0.tgz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/openldap-2.7.0-consolidated-1.patch" &&
    autoconf &&

    ./configure --prefix=/usr         \
                --sysconfdir=/etc     \
                --localstatedir=/var  \
                --libexecdir=/usr/lib \
                --disable-static      \
                --disable-debug       \
                --with-tls=openssl    \
                --without-cyrus-sasl    \
                --without-systemd     \
                --enable-dynamic      \
                --enable-crypt        \
                --enable-spasswd      \
                --enable-slapd        \
                --enable-modules      \
                --enable-rlookups     \
                --enable-backends=mod \
                --disable-sql         \
                --disable-wt          \
                --enable-overlays=mod &&

    make depend &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    getent group ldap >/dev/null || groupadd -g 83 ldap
    getent passwd ldap >/dev/null || useradd  -c "OpenLDAP Daemon Owner"           -d /var/lib/openldap -u 83           -g ldap -s /bin/false ldap
    make DESTDIR="$pkgdir" install
    sed -e "s/\.la/.so/" -i "$pkgdir"/etc/openldap/slapd.{conf,ldif}{,.default}
    install -v -dm700 -o ldap -g ldap "$pkgdir"/var/lib/openldap
    install -v -dm700 -o ldap -g ldap "$pkgdir"/etc/openldap/slapd.d
    chmod -v 640 "$pkgdir"/etc/openldap/slapd.{conf,ldif}
    chown -v root:ldap "$pkgdir"/etc/openldap/slapd.{conf,ldif}
    install -v -dm755 "$pkgdir"/usr/share/doc/openldap-2.7.0
    mkdir -p "$pkgdir/usr/share/doc"
    cp -vfr doc/{drafts,rfc,guide} "$pkgdir"/usr/share/doc/openldap-2.7.0
}

post_install() {
    getent group ldap >/dev/null || groupadd -g 83 ldap
    getent passwd ldap >/dev/null || useradd  -c "OpenLDAP Daemon Owner"           -d /var/lib/openldap -u 83           -g ldap -s /bin/false ldap
}
