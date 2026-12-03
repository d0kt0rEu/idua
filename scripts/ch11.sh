#!/bin/bash
# LFS 13.1-systemd chapter 11, "The End": the release files, with Idua's names.
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter11/theend.html
#
#   /sources/ch11.sh        (in the chroot, or on the booted Idua system)
#
# The book writes /etc/lfs-release, /etc/lsb-release and /etc/os-release.
# Idua ships them in idua-base 2 (~/idua/recipes/idua-base), together with
# a prompt (/etc/bashrc) and /etc/skel for new users. os-release lives in
# /usr/lib, as on Arch, and /etc/os-release is a link to it.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run me as root."; exit 1; }
if ! pwpm -l 2>/dev/null | grep '^idua-base ' >/dev/null; then
    echo "idua-base isn't installed: run ch9.sh first."
    exit 1
fi

/sources/install-recipe.sh idua-base

if [ "$(readlink /etc/os-release 2>/dev/null)" != ../usr/lib/os-release ]; then
    if [ -e /etc/os-release ] || [ -L /etc/os-release ]; then
        mv -v /etc/os-release /etc/os-release.lfs-old
    fi
    ln -sv ../usr/lib/os-release /etc/os-release
fi

echo
echo "$(. /etc/os-release && echo "$PRETTY_NAME") · LFS $(cat /etc/lfs-release) · $(pwpm -l | grep '^idua-base ')"
echo "That's the end of the LFS book. The new prompt shows from your next login."
