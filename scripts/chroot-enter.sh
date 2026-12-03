#!/bin/bash
# Enter the LFS chroot (LFS 13.1-systemd, chapter 7.2–7.4).
#   sudo ~/idua/scripts/chroot-enter.sh
#
# Use it every time you go into the chroot, from chapter 7 on (also after a
# reboot). Each step only happens if it's still needed:
#   7.2  hand $LFS from the lfs user to root (only the first time)
#   7.3  mount /dev, /dev/pts, /proc, /sys, /run and /dev/shm into $LFS
#   7.4  chroot in, with a clean environment
# It also copies the chroot-side scripts (ch7.sh, ...) into $LFS/sources,
# where you'll find them as /sources inside.
#
# Leave with `exit`. Before a backup, run chroot-leave.sh to unmount.
set -euo pipefail

LFS=/mnt/lfs   # fixed here on purpose: root's environment may not have it
here=$(dirname "$(readlink -f "$0")")

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted. Run: sudo $here/mount-lfs.sh"; exit 1; }
# Mounted twice (mount run again on top of it)? The top copy hides the
# chroot's mounts underneath, and the checks below would get them wrong.
if [ "$(findmnt -rn -o TARGET | grep -cx "$LFS")" -gt 1 ]; then
    echo "$LFS is mounted more than once. Remove the extra copy with: sudo umount $LFS"
    exit 1
fi

# 7.2 Changing ownership. --from lfs only touches files lfs still owns, so
# running it again later changes nothing.
if [ "$(stat -c %U "$LFS/usr")" = lfs ]; then
    echo "=== 7.2 handing $LFS from lfs to root ==="
    chown --from lfs -R root:root $LFS/{usr,var,etc,tools}
    case $(uname -m) in
      x86_64) chown --from lfs -R root:root $LFS/lib64 ;;
    esac
fi

# 7.3 Virtual kernel file systems: they live in memory, and programs inside
# the chroot need them (devices, processes, terminals).
mkdir -p $LFS/{dev,proc,sys,run}
mountpoint -q $LFS/dev     || mount -v --bind /dev $LFS/dev
mountpoint -q $LFS/dev/pts || mount -vt devpts devpts -o gid=5,mode=0620 $LFS/dev/pts
mountpoint -q $LFS/proc    || mount -vt proc proc $LFS/proc
mountpoint -q $LFS/sys     || mount -vt sysfs sysfs $LFS/sys
mountpoint -q $LFS/run     || mount -vt tmpfs tmpfs $LFS/run
if [ -h $LFS/dev/shm ]; then
  install -v -d -m 1777 "$LFS$(realpath /dev/shm)"
else
  mountpoint -q $LFS/dev/shm || mount -vt tmpfs -o nosuid,nodev tmpfs $LFS/dev/shm
fi

# The scripts that run inside the chroot.
for s in "$here"/ch7.sh "$here"/ch8.sh "$here"/ch9.sh "$here"/ch10.sh "$here"/ch11.sh "$here"/install-recipe.sh "$here"/repack-scripts.sh; do
    if [ -e "$s" ]; then
        install -m 755 "$s" "$LFS/sources/"
    fi
done
# The kernel config fragments, for ch10.sh.
if [ -d "$here/../kernel" ]; then
    install -d "$LFS/sources/idua-kernel"
    install -m 644 "$here"/../kernel/*.config "$LFS/sources/idua-kernel/"
fi
# The recipes, for install-recipe.sh (a fresh copy each time).
if [ -d "$here/../recipes" ]; then
    rm -rf "$LFS/sources/idua-recipes"
    cp -r "$here/../recipes" "$LFS/sources/idua-recipes"
fi

# pwpm itself. Once it's a package (pack-pwpm.sh), the package owns
# /usr/bin/pwpm and pack-pwpm.sh or pwpm -Us update it. Before that (a new
# build of chapter 8), your latest build from ~/idua/pwpm is copied in.
pwpm="$here/../pwpm/target/release/pwpm"
if [ -d "$LFS/var/lib/pwpm/local/pwpm" ]; then
    echo "pwpm is installed as a package (pwpm -l pwpm); pack-pwpm.sh updates it"
elif [ -x "$pwpm" ]; then
    install -m 755 "$pwpm" "$LFS/usr/bin/pwpm"
    echo "pwpm copied into the chroot as /usr/bin/pwpm (not a package yet: pack-pwpm.sh makes it one)"
fi

# 7.4 Entering the chroot. env -i: start with an empty environment, so nothing
# from Arch leaks in. PATH no longer has /tools/bin: the cross-tools are done.
echo "=== entering the chroot (leave with: exit) ==="
chroot "$LFS" /usr/bin/env -i   \
    HOME=/root                  \
    TERM="$TERM"                \
    PS1='(lfs chroot) \u:\w\$ ' \
    PATH=/usr/bin:/usr/sbin     \
    MAKEFLAGS="-j $(nproc) "      \
    TESTSUITEFLAGS="-j $(nproc) " \
    /bin/bash --login
