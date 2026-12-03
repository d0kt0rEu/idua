#!/bin/bash
# LFS 13.1-systemd chapter 7.5–7.13, run INSIDE the chroot, as root.
# Every command is the book's, word for word:
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter07/
#
#   sudo ~/idua/scripts/chroot-enter.sh     (on Arch: enters the chroot)
#   /sources/ch7.sh                         (inside the chroot)
#
# Steps:
#   7.5–7.6  directories, /etc/passwd, /etc/group, log files (only once)
#   7.7–7.12 Gettext, Bison, Perl, Python, Texinfo, Util-linux
#   7.13     cleanup: docs, .la files and /tools (the cross-toolchain) removed
# Safe to run again after a failure: finished steps are skipped.
#   ONLY=perl /sources/ch7.sh   rebuild just one package
set -uo pipefail

SBU=21.1
LOGS=/sources/ch7-logs

# ---------- the one check that matters: are we really inside the chroot? ----------
# This script writes /etc/passwd and deletes /usr/share/doc. On Arch, that
# would wreck the system. Inside a chroot, / is a different directory from
# the one process 1 (systemd, outside) sees as its root.
# If /proc/1/root can't be read, fall back to a marker only the LFS partition
# has: chapter 6's logs at /sources (on Arch they're at /mnt/lfs/sources).
inside=no
if root1=$(stat -c %d:%i /proc/1/root/. 2>/dev/null); then
    [ "$(stat -c %d:%i /)" != "$root1" ] && inside=yes
elif [ -d /sources/ch6-logs ] && [ ! -e /mnt/lfs/sources ]; then
    inside=yes
fi
if [ "$inside" != yes ] || [ ! -d /sources/ch6-logs ]; then
    echo "Refusing to run: this is not the LFS chroot. Enter it with chroot-enter.sh first."
    exit 1
fi
[ "$(id -u)" -eq 0 ] || { echo "Run me as root inside the chroot."; exit 1; }
[ -d /sources ] || { echo "/sources is missing: is this the LFS chroot?"; exit 1; }
mkdir -p "$LOGS"

# ---------- 7.5–7.6: directories and essential files (only the first time) ----------

setup() {
    mkdir -pv /{boot,home,mnt,opt,srv}

    mkdir -pv /etc/{opt,sysconfig}
    mkdir -pv /lib/firmware
    mkdir -pv /media/{floppy,cdrom}
    mkdir -pv /usr/{,local/}{include,src}
    mkdir -pv /usr/lib/locale
    mkdir -pv /usr/local/{bin,lib,sbin}
    mkdir -pv /usr/{,local/}share/{color,dict,doc,info,locale,man}
    mkdir -pv /usr/{,local/}share/{misc,terminfo,zoneinfo}
    mkdir -pv /usr/{,local/}share/man/man{1..8}
    mkdir -pv /var/{cache,local,log,mail,opt,spool}
    mkdir -pv /var/lib/{color,misc,locate}

    ln -sfv /run /var/run
    ln -sfv /run/lock /var/lock

    install -dv -m 0750 /root
    install -dv -m 1777 /tmp /var/tmp

    ln -sfv /proc/self/mounts /etc/mtab   # book: -sv; -f so a retry doesn't fail

    cat > /etc/hosts << EOF
127.0.0.1  localhost $(hostname)
::1        localhost
EOF

    cat > /etc/passwd << "EOF"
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

    cat > /etc/group << "EOF"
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

    echo "tester:x:101:101::/home/tester:/bin/bash" >> /etc/passwd
    echo "tester:x:101:" >> /etc/group
    install -o tester -d /home/tester

    # (The book runs `exec /usr/bin/bash --login` here, so the prompt shows
    #  "root" instead of "I have no name!". Do that yourself after the script.)

    touch /var/log/{btmp,lastlog,faillog,wtmp}
    chgrp -v utmp /var/log/lastlog
    chmod -v 664  /var/log/lastlog
    chmod -v 600  /var/log/btmp
}

# ---------- 7.7–7.12: the book's commands, one function per package ----------

b_gettext() {
    ./configure --disable-shared
    make
    cp -v gettext-tools/src/{msgfmt,msgmerge,xgettext} /usr/bin
}

b_bison() {
    ./configure --prefix=/usr \
                --docdir=/usr/share/doc/bison-3.8.2
    make
    make install
}

b_perl() {
    sh Configure -des                                         \
                 -D prefix=/usr                               \
                 -D vendorprefix=/usr                         \
                 -D useshrplib                                \
                 -D privlib=/usr/lib/perl5/5.44/core_perl     \
                 -D archlib=/usr/lib/perl5/5.44/core_perl     \
                 -D sitelib=/usr/lib/perl5/5.44/site_perl     \
                 -D sitearch=/usr/lib/perl5/5.44/site_perl    \
                 -D vendorlib=/usr/lib/perl5/5.44/vendor_perl \
                 -D vendorarch=/usr/lib/perl5/5.44/vendor_perl
    make
    make install
}

# Python: messages about modules it can't build yet (like "Python requires a
# OpenSSL 1.1.1 or newer") are expected; only make itself failing matters.
b_python() {
    ./configure --prefix=/usr       \
                --enable-shared     \
                --without-ensurepip \
                --without-static-libpython
    make
    make install
}

b_texinfo() {
    ./configure --prefix=/usr
    make
    make install
}

b_utillinux() {
    mkdir -pv /var/lib/hwclock
    ./configure --libdir=/usr/lib     \
                --runstatedir=/run    \
                --disable-chfn-chsh   \
                --disable-login       \
                --disable-nologin     \
                --disable-su          \
                --disable-setpriv     \
                --disable-runuser     \
                --disable-pylibmount  \
                --disable-static      \
                --disable-liblastlog2 \
                --without-python      \
                ADJTIME_PATH=/var/lib/hwclock/adjtime \
                --docdir=/usr/share/doc/util-linux-2.42.2
    make
    make install
}

# ---------- 7.13: cleanup. Removes the cross-toolchain for good. ----------

cleanup() {
    rm -rf /usr/share/{info,man,doc}/*
    find /usr/{lib,libexec} -name \*.la -delete
    rm -rf /tools
}

# section, folder name, function, book SBU
PACKAGES=(
    "7.7  gettext-1.0        b_gettext   1.5"
    "7.8  bison-3.8.2        b_bison     0.2"
    "7.9  perl-5.44.0        b_perl      0.6"
    "7.10 Python-3.14.7      b_python    0.5"
    "7.11 texinfo-7.3        b_texinfo   0.2"
    "7.12 util-linux-2.42.2  b_utillinux 0.2"
)

# ---------- the machinery (same as ch6.sh) ----------

# step <section> <name> <function>: a step with no source to unpack
step() {
    local sec=$1 name=$2 fn=$3
    if [ -e "$LOGS/$name.done" ]; then
        printf '  %-5s %-19s already done, skipping\n' "$sec" "$name"
        return 0
    fi
    printf '▸ %-5s %-19s ...' "$sec" "$name"
    ( set -e; "$fn" ) > "$LOGS/$name.log" 2>&1
    if [ $? -ne 0 ]; then
        printf '\r\033[K✗ %-5s %-19s FAILED\n\n' "$sec" "$name"
        tail -n 25 "$LOGS/$name.log"
        echo; echo "Send Claude the lines above."
        exit 1
    fi
    touch "$LOGS/$name.done"
    printf '\r\033[K✓ %-5s %-19s done\n' "$sec" "$name"
}

# build <section> <folder> <function> <book SBU>
build() {
    local sec=$1 dir=$2 fn=$3 book=$4
    local log=$LOGS/$dir.log done=$LOGS/$dir.done
    local name=${dir%-*}

    if [ -n "${ONLY:-}" ] && [ "$ONLY" != "$name" ]; then return 0; fi
    if [ -e "$done" ] && [ -z "${ONLY:-}" ]; then
        printf '  %-5s %-19s already built, skipping\n' "$sec" "$dir"
        return 0
    fi

    local tarballs=(/sources/"$dir".tar.*)
    if [ ! -e "${tarballs[0]}" ] || [ ${#tarballs[@]} -ne 1 ]; then
        echo "✗ $sec $dir: expected one $dir.tar.* in /sources, found: ${tarballs[*]}"
        exit 1
    fi

    printf '▸ %-5s %-19s building...' "$sec" "$dir"
    cd /sources
    rm -rf "$dir"
    local start=$EPOCHREALTIME
    (
        set -e
        tar -xf "${tarballs[0]}"
        cd "$dir"
        "$fn"
    ) > "$log" 2>&1
    local status=$?
    local secs sbu
    secs=$(awk -v a="$start" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }')
    sbu=$(awk -v s="$secs" -v u="$SBU" 'BEGIN { printf "%.1f", s / u }')

    if [ $status -ne 0 ]; then
        printf '\r\033[K✗ %-5s %-19s FAILED after %ss\n\n' "$sec" "$dir" "$secs"
        echo "Last lines of $log:"
        tail -n 25 "$log"
        echo
        echo "The unpacked source is still in /sources/$dir. Send Claude the lines above."
        echo "Run the script again to retry; finished steps are skipped."
        exit 1
    fi

    cd /sources
    rm -rf "$dir"
    touch "$done"
    printf '\r\033[K✓ %-5s %-19s %6ss  %4s SBU  (book %s)\n' "$sec" "$dir" "$secs" "$sbu" "$book"
    printf '%s %s %s %s %s\n' "$sec" "$dir" "$secs" "$sbu" "$book" >> "$LOGS/times.txt"
}

echo "LFS chapter 7 inside the chroot: MAKEFLAGS=${MAKEFLAGS:-}"
echo "Logs: $LOGS"
echo
[ -n "${ONLY:-}" ] || step "7.5" "directories+files" setup
for p in "${PACKAGES[@]}"; do
    # shellcheck disable=SC2086
    build $p
done
if [ -z "${ONLY:-}" ]; then
    step "7.13" "cleanup" cleanup
    echo
    echo "Chapter 7 done. Now run:  exec /usr/bin/bash --login"
    echo "(the prompt then says root). Then exit, and back up from Arch."
fi
