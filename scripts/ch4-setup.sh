#!/bin/bash
# LFS chapter 4 (4.2–4.4): directory layout, the lfs user, and its clean build environment.
# Run as root with LFS set:   sudo LFS=/mnt/lfs ~/idua/scripts/ch4-setup.sh
#
# Every command is the book's; the script only adds checks so it's safe to re-run.
set -euo pipefail

LFS=${LFS:?LFS is not set. Use: sudo LFS=/mnt/lfs $0}
[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted. Run mount-lfs.sh first."; exit 1; }
umask 022

echo "=== 4.2 Limited directory layout ==="
# /bin, /lib and /sbin are symlinks into /usr, like Arch (merged /usr).
mkdir -pv "$LFS"/{etc,var} "$LFS"/usr/{bin,lib,sbin}
for i in bin lib sbin; do
    [ -L "$LFS/$i" ] || ln -sv "usr/$i" "$LFS/$i"
done
case $(uname -m) in
    x86_64) mkdir -pv "$LFS/lib64" ;;
esac
# The cross-toolchain from chapter 5 goes here, kept apart from the final system.
mkdir -pv "$LFS/tools"

echo "=== 4.3 The lfs user ==="
# Building as an unprivileged user means a wrong 'make install' can't damage Arch.
getent group lfs >/dev/null || groupadd lfs
if id lfs &>/dev/null; then
    echo "user lfs already exists"
else
    useradd -s /bin/bash -g lfs -m -k /dev/null lfs
fi
chown -v lfs "$LFS"/{usr{,/*},var,etc,tools}
case $(uname -m) in
    x86_64) chown -v lfs "$LFS/lib64" ;;
esac

echo "=== 4.4 lfs's environment ==="
# .bash_profile: replace the login shell with one that has an EMPTY environment,
# so nothing from Arch (CFLAGS, PATH extras, aliases) leaks into the build.
cat > ~lfs/.bash_profile << "EOF"
exec env -i HOME=$HOME TERM=$TERM PS1='\u:\w\$ ' /bin/bash
EOF

# .bashrc: only what the build needs. $LFS/tools/bin comes first in PATH so the
# new cross-tools win over Arch's as soon as they're built. set +h turns off
# bash's command hashing for the same reason.
cat > ~lfs/.bashrc << "EOF"
set +h
umask 022
LFS=/mnt/lfs
LC_ALL=POSIX
LFS_TGT=$(uname -m)-lfs-linux-gnu
PATH=/usr/bin
if [ ! -L /bin ]; then PATH=/bin:$PATH; fi
PATH=$LFS/tools/bin:$PATH
CONFIG_SITE=$LFS/usr/share/config.site
export LFS LC_ALL LFS_TGT PATH CONFIG_SITE
export MAKEFLAGS=-j$(nproc)
EOF
chown lfs:lfs ~lfs/.bash_profile ~lfs/.bashrc

# Arch's /etc/bash.bashrc would be read by lfs's shell and pollute it, so the book
# moves it aside. Your zsh is unaffected; bash shells lose Arch's default bash prompt.
# Put it back once the build no longer uses the lfs user (after chapter 7):
#   sudo mv -v /etc/bash.bashrc.NOUSE /etc/bash.bashrc
[ ! -e /etc/bash.bashrc ] || mv -v /etc/bash.bashrc /etc/bash.bashrc.NOUSE

echo
echo "Done. Next:"
echo "  sudo passwd lfs      # give lfs a password (or just use: sudo su - lfs)"
echo "  su - lfs             # then check: echo \$LFS \$LFS_TGT \$MAKEFLAGS"
