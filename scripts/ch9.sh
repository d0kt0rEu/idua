#!/bin/bash
# LFS 13.1-systemd chapter 9 (system configuration), run INSIDE the chroot, as root.
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter09/
#
#   sudo ~/idua/scripts/chroot-enter.sh     (on Arch: enters the chroot)
#   /sources/ch9.sh                         (inside the chroot)
#
# The book writes every file straight into /etc. Idua splits them in two:
#
#   idua-base, a pwpm package: what every Idua install has. /etc/profile,
#     /etc/inputrc, /etc/shells and /etc/hosts as config files, a wired DHCP
#     setup for systemd-networkd, and boot messages kept on tty1.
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

PKGS=/sources/packages
STAGE=/sources/pkg
BASE_VER=1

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
PKG=$STAGE/idua-base
F=$PKG/usr/share/factory/etc
rm -rf "$PKG"
mkdir -p "$F" "$PKG/.pwpm" \
         "$PKG/usr/lib/systemd/network" \
         "$PKG/usr/lib/systemd/system/getty@tty1.service.d"

# 9.2.4: localhost and the machine's own name come from the myhostname
# module (nsswitch.conf has it), so only the book's IPv6 entries are here.
cat > "$F/hosts" << "EOF"
# Begin /etc/hosts

::1       ip6-localhost ip6-loopback
ff02::1   ip6-allnodes
ff02::2   ip6-allrouters

# End /etc/hosts
EOF

# 9.7, the book's /etc/profile
cat > "$F/profile" << "EOF"
# Begin /etc/profile

for i in $(locale); do
  unset ${i%=*}
done

if [[ "$TERM" = linux ]]; then
  export LANG=C.UTF-8
else
  source /etc/locale.conf

  for i in $(locale); do
    key=${i%=*}
    if [[ -v $key ]]; then
      export $key
    fi
  done
fi

# End /etc/profile
EOF

# 9.8, the book's /etc/inputrc
cat > "$F/inputrc" << "EOF"
# Begin /etc/inputrc
# Modified by Chris Lynn <roryo@roryo.dynup.net>

# Allow the command prompt to wrap to the next line
set horizontal-scroll-mode Off

# Enable 8-bit input
set meta-flag On
set input-meta On

# Turns off 8th bit stripping
set convert-meta Off

# Keep the 8th bit for display
set output-meta On

# none, visible or audible
set bell-style none

# All of the following map the escape sequence of the value
# contained in the 1st argument to the readline specific functions
"\eOd": backward-word
"\eOc": forward-word

# for linux console
"\e[1~": beginning-of-line
"\e[4~": end-of-line
"\e[5~": beginning-of-history
"\e[6~": end-of-history
"\e[3~": delete-char
"\e[2~": quoted-insert

# for xterm
"\eOH": beginning-of-line
"\eOF": end-of-line

# for Konsole
"\e[H": beginning-of-line
"\e[F": end-of-line

# uncomment for history search mode with up/down
# "\e[A": history-search-backward
# "\e[B": history-search-forward

# End /etc/inputrc
EOF

# 9.9, the book's /etc/shells
cat > "$F/shells" << "EOF"
# Begin /etc/shells

/bin/sh
/bin/bash

# End /etc/shells
EOF

# 9.2.1.3, the book's DHCP setup, for every wired card. The interface name
# (enp5s0, say) is only known after the first boot, so this matches all
# wired names (en*). It lives in /usr/lib: a file of the same name, or with
# a lower number, in /etc/systemd/network overrides it.
cat > "$PKG/usr/lib/systemd/network/90-idua-wired.network" << "EOF"
[Match]
Name=en*

[Network]
DHCP=ipv4

[DHCPv4]
UseDomains=true
EOF

# 9.10.2: keep the boot messages on tty1 instead of clearing the screen.
cat > "$PKG/usr/lib/systemd/system/getty@tty1.service.d/noclear.conf" << "EOF"
[Service]
TTYVTDisallocate=no
EOF

cat > "$PKG/.pwpm/pkg.def" << EOF
format = 1

[package]
name    = "idua-base"
version = "$BASE_VER"
release = 1
arch    = "x86_64"
system  = true
license = "GPL-3.0-or-later"

[meta]
files = "files.tsv"

[install]
config = ["etc/hosts", "etc/inputrc", "etc/profile", "etc/shells"]
EOF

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

(cd "$PKGS" && pwpm -b "$PKG/.pwpm/pkg.def")
pwpm -i "$PKGS/idua-base-$BASE_VER-1-x86_64.pkg.tar.zst"
rm -rf "$PKG"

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
