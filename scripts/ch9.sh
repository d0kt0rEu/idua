#!/bin/bash
# LFS 13.1-systemd chapter 9 (system configuration), run INSIDE the chroot, as root.
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter09/
#
#   sudo ~/idua/scripts/chroot-enter.sh     (on Arch: enters the chroot)
#   /sources/ch9.sh                         (inside the chroot)
#
# The book writes every file straight into /etc. Idua splits them in two:
#
#   idua-base, a pwpm package (recipe: ~/idua/recipes/idua-base): what every
#     Idua install has. /etc/profile, /etc/inputrc, /etc/shells and /etc/hosts
#     as config files, a wired DHCP setup for systemd-networkd, and boot
#     messages kept on tty1.
#   this machine's own settings, written live and owned by no package (like
#     Arch's installer writes them): /etc/hostname, /etc/locale.conf,
#     /etc/vconsole.conf.
#
# Safe to run again.
set -euo pipefail

# ---------- this machine ----------
HOST=idua
LOCALE=en_US.UTF-8
KEYMAP=us
FONT=Lat2-Terminus16            # the book's console font, covers C.UTF-8's glyphs
# The hardware clock is in UTC, like Arch's: then the book needs no
# /etc/adjtime (systemd-timedated assumes UTC without one).


# ---------- are we really inside the chroot? (see ch7.sh) ----------
inside=no
if root1=$(stat -c %d:%i /proc/1/root/. 2>/dev/null); then
    [ "$(stat -c %d:%i /)" != "$root1" ] && inside=yes
elif [ -d /sources/ch6-logs ] && [ ! -e /mnt/lfs/sources ]; then
    inside=yes
fi
if [ "$inside" != yes ] || [ ! -e /sources/ch8-logs/cleanup.done ]; then
    echo "Refusing to run: this is not the LFS chroot (or chapter 8 isn't done)."
    exit 1
fi
[ "$(id -u)" -eq 0 ] || { echo "Run me as root inside the chroot."; exit 1; }

# ---------- idua-base ----------
# What every Idua install has: /etc/profile, /etc/inputrc, /etc/shells and
# /etc/hosts (9.2.4, 9.7-9.9) as config files, DHCP on every wired card
# (9.2.1.3, matched as en* since the card's name is only known after boot),
# boot messages kept on tty1 (9.10.2), and from version 2 the prompt and
# chapter 11's release files. The files are in ~/idua/recipes/idua-base.

# First install only: chapter 7 wrote its own /etc/hosts, and pwpm keeps an
# existing file and saves its version as .new. Move such files aside so
# idua-base's versions go in; the old ones stay as *.lfs-old.
if ! pwpm -l | grep '^idua-base ' >/dev/null; then
    for f in hosts inputrc profile shells; do
        if [ -e "/etc/$f" ]; then
            mv -v "/etc/$f" "/etc/$f.lfs-old"
        fi
    done
fi
/sources/install-recipe.sh idua-base

# ---------- this machine's settings (9.2.3, 9.6, 9.7) ----------
# 9.7: the locale must exist (glibc made it in chapter 8)
if [ "$(LC_ALL=$LOCALE locale charmap 2>/dev/null)" != UTF-8 ]; then
    echo "The locale $LOCALE isn't installed; send Claude this line."
    exit 1
fi
echo "$HOST" > /etc/hostname
cat > /etc/locale.conf << EOF
LANG=$LOCALE
EOF
cat > /etc/vconsole.conf << EOF
KEYMAP=$KEYMAP
FONT=$FONT
EOF
if [ -e /etc/adjtime ] && grep -qx LOCAL /etc/adjtime; then
    echo "Note: /etc/adjtime says LOCAL, but this machine's clock is UTC. Remove it: rm /etc/adjtime"
fi
# 9.2.2.1: systemd-resolved makes /etc/resolv.conf a link at boot, unless a
# file is already there.
if [ -e /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then
    echo "Note: /etc/resolv.conf is a plain file; systemd-resolved only takes over if it's gone."
    echo "      If you made it for the chroot, remove it before booting: rm /etc/resolv.conf"
fi

echo
echo "Chapter 9 is done:"
printf '  %-20s %s\n' hostname "$(cat /etc/hostname)" \
                      locale "$(cat /etc/locale.conf)" \
                      console "$(tr '\n' ' ' < /etc/vconsole.conf)" \
                      clock "UTC (no /etc/adjtime)" \
                      network "DHCP on every wired card (en*)"
pwpm -l | grep '^idua-base '
