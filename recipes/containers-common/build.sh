# containers-common: files/usr/share/factory/etc/containers become /etc configs
# shellcheck shell=bash disable=SC2154
package() {
    cp -R --no-preserve=mode,ownership "$srcdir/files/." "$pkgdir/"
    chmod -R u=rwX,go=rX "$pkgdir"
    install -d -m755 "$pkgdir/usr/share/containers" "$pkgdir/var/lib/containers"
}

post_install() {
    # 65536 IDs per user, from 100000 up, in UID order, for users without any
    touch /etc/subuid /etc/subgid
    local name uid next f added
    next=$(awk -F: 'NF == 3 && $2 + $3 > m { m = $2 + $3 } END { print (m > 100000 ? m : 100000) }' /etc/subuid /etc/subgid)
    while IFS=: read -r name _ uid _; do
        [ "$uid" -ge 1000 ] && [ "$uid" -lt 60000 ] || continue
        added=no
        for f in /etc/subuid /etc/subgid; do
            grep -q "^$name:" "$f" || { echo "$name:$next:65536" >> "$f"; added=yes; }
        done
        [ $added = no ] || next=$((next + 65536))
    done < /etc/passwd
}
