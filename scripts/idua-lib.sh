# shellcheck shell=bash
# Shared by idua-install.sh and ppr-build.sh (sourced, not run).
#   idua_get_pwpm <workdir>     prints the path of a static pwpm from ppr, after
#                               checking the index's signature against ppr's key
#                               with openssl, and the package against the index
#                               (the index's body is left in <workdir>/body)
#   idua_layout <dir>           an empty Idua system: folders, /bin -> usr/bin,
#                               the loader link in /lib64, /etc/passwd and
#                               /etc/group (LFS 4.2, 5.5, 7.5, 7.6), ppr's key
#   idua_mount_api <dir>        /proc, /sys, /dev, /run inside it, for install
#   idua_umount_api <dir>       scripts and builds (chroot)

# ppr's public key (the same as idua-base's /usr/share/pwpm/keys/ppr.pub);
# PPR_KEY and INDEX_URL can point elsewhere (a fork's repo, a test repo)
PPR_KEY=${PPR_KEY:-a2d3a255fb4aaa17b95723c973e2b556cc7c27e38420908ed44282cceb8ba309}
INDEX_URL=${INDEX_URL:-https://raw.githubusercontent.com/d0kt0rEu/ppr/main/x86_64/index.toml}

_unhex() { printf '%b' "$(sed 's/../\\x&/g' <<< "$1")"; }

# Download ppr's index and check its signature; the body goes to <dir>/body
idua_index() {
    local w=$1 alg sig
    curl -fsSL "$INDEX_URL" -o "$w/index.toml" || { echo "can't download $INDEX_URL" >&2; return 1; }
    read -r _ _ alg _ sig < <(head -n1 "$w/index.toml")
    [ "$alg" = ed25519 ] || { echo "ppr's index isn't signed" >&2; return 1; }
    tail -n +2 "$w/index.toml" > "$w/body"
    _unhex "302a300506032b6570032100$PPR_KEY" > "$w/key.der"
    _unhex "$sig" > "$w/sig"
    openssl pkeyutl -verify -pubin -keyform DER -inkey "$w/key.der" -rawin \
        -in "$w/body" -sigfile "$w/sig" >/dev/null ||
        { echo "ppr's index doesn't match ppr's key: stopping" >&2; return 1; }
}

idua_get_pwpm() {
    local w=$1 files file sha
    idua_index "$w" || return 1
    files=$(awk -F'"' '/^files = /{ print $2; exit }' "$w/body")
    read -r file sha < <(awk -F'"' '/^\[\[package\]\]/ { n = "" } /^name = / { n = $2 }
        n == "pwpm" && /^file = / { f = $2 } n == "pwpm" && /^sha256 = / { s = $2 }
        END { print f, s }' "$w/body")
    [ -n "$file" ] && [ -n "$sha" ] || { echo "ppr has no pwpm" >&2; return 1; }
    curl -fsSL "$files/$file" -o "$w/$file"
    echo "$sha  $w/$file" | sha256sum -c --quiet >&2 || { echo "$file doesn't match the index: stopping" >&2; return 1; }
    tar --zstd -xf "$w/$file" -C "$w" usr/bin/pwpm
    echo "$w/usr/bin/pwpm"
}

idua_layout() {
    (
    set -e
    cd "$1"
    mkdir -p usr/{bin,lib,sbin} lib64
    for d in bin lib sbin; do [ -e "$d" ] || ln -s "usr/$d" "$d"; done
    for l in ld-linux-x86-64.so.2 ld-lsb-x86-64.so.3; do
        [ -e "lib64/$l" ] || [ -L "lib64/$l" ] || ln -s ../lib/ld-linux-x86-64.so.2 "lib64/$l"
    done
    mkdir -p {boot,home,mnt,opt,srv,dev,proc,sys,run} etc/{opt,sysconfig} usr/lib/firmware media/{floppy,cdrom}
    mkdir -p usr/{,local/}{include,src} usr/lib/locale usr/local/{bin,lib,sbin}
    mkdir -p usr/{,local/}share/{color,dict,doc,info,locale,man,misc,terminfo,zoneinfo}
    mkdir -p usr/{,local/}share/man/man{1..8} var/{cache,local,log,mail,opt,spool} var/lib/{color,misc,locate}
    [ -e var/run ] || ln -s /run var/run
    [ -e var/lock ] || ln -s /run/lock var/lock
    install -d -m 0750 root
    install -d -m 1777 tmp var/tmp
    [ -e etc/mtab ] || ln -s /proc/self/mounts etc/mtab
    cat > etc/passwd << "EOF"
root:x:0:0:root:/root:/bin/bash
bin:x:1:1:bin:/dev/null:/usr/bin/false
daemon:x:6:6:Daemon User:/dev/null:/usr/bin/false
messagebus:x:18:18:D-Bus Message Daemon User:/run/dbus:/usr/bin/false
systemd-journal-gateway:x:73:73:systemd Journal Gateway:/:/usr/bin/false
systemd-journal-remote:x:74:74:systemd Journal Remote:/:/usr/bin/false
systemd-journal-upload:x:75:75:systemd Journal Upload:/:/usr/bin/false
systemd-network:x:76:76:systemd Network Management:/:/usr/bin/false
systemd-resolve:x:77:77:systemd Resolver:/:/usr/bin/false
systemd-timesync:x:78:78:systemd Time Synchronization:/:/usr/bin/false
systemd-coredump:x:79:79:systemd Core Dumper:/:/usr/bin/false
uuidd:x:80:80:UUID Generation Daemon User:/dev/null:/usr/bin/false
systemd-oom:x:81:81:systemd Out Of Memory Daemon:/:/usr/bin/false
nobody:x:65534:65534:Unprivileged User:/dev/null:/usr/bin/false
EOF
    cat > etc/group << "EOF"
root:x:0:
bin:x:1:daemon
sys:x:2:
kmem:x:3:
tape:x:4:
tty:x:5:
daemon:x:6:
floppy:x:7:
disk:x:8:
lp:x:9:
dialout:x:10:
audio:x:11:
video:x:12:
utmp:x:13:
clock:x:14:
cdrom:x:15:
adm:x:16:
messagebus:x:18:
systemd-journal:x:23:
input:x:24:
mail:x:34:
kvm:x:61:
systemd-journal-gateway:x:73:
systemd-journal-remote:x:74:
systemd-journal-upload:x:75:
systemd-network:x:76:
systemd-resolve:x:77:
systemd-timesync:x:78:
systemd-coredump:x:79:
uuidd:x:80:
systemd-oom:x:81:
wheel:x:97:
users:x:999:
nogroup:x:65534:
EOF
    touch var/log/{btmp,lastlog,faillog,wtmp}
    chgrp 13 var/log/lastlog
    chmod 664 var/log/lastlog
    chmod 600 var/log/btmp
    install -D -m644 /dev/null etc/pwpm/keys/ppr.pub
    echo "$PPR_KEY" > etc/pwpm/keys/ppr.pub
    # Name lookups for install scripts and builds that download
    rm -f etc/resolv.conf
    cp -L /etc/resolv.conf etc/resolv.conf
    )
}

idua_mount_api() {
    local d=$1
    mountpoint -q "$d/proc" || mount -t proc proc "$d/proc"
    mountpoint -q "$d/sys" || { mount --rbind /sys "$d/sys"; mount --make-rslave "$d/sys"; }
    mountpoint -q "$d/dev" || { mount --rbind /dev "$d/dev"; mount --make-rslave "$d/dev"; }
    mountpoint -q "$d/run" || mount -t tmpfs tmpfs "$d/run"
}

idua_umount_api() {
    local d=$1 m
    for m in run dev sys proc; do
        mountpoint -q "$d/$m" && { umount -R "$d/$m" 2>/dev/null || umount -lR "$d/$m"; }
    done
    return 0
}
