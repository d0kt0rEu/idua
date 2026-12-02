#!/bin/bash
# Tarball backup of the whole LFS partition, taken after each chapter.
# Run as root:   sudo LFS=/mnt/lfs ~/idua/scripts/backup-lfs.sh ch4
#
# Writes   ~/lfs-backups/idua-<label>-<date>.tar.zst   on the Arch disk.
# $LFS/sources is left out by default (ch3-sources.sh re-downloads it); add
# --with-sources to keep it.
#
# Restore (wipes what's there now!):
#   sudo rm -rf /mnt/lfs/* && sudo tar -xpf <backup> -C /mnt/lfs
set -euo pipefail

LFS=${LFS:?LFS is not set. Use: sudo LFS=/mnt/lfs $0 <label>}
label=${1:?Give a label, e.g. ch4}
with_sources=${2:-}

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted."; exit 1; }

# From chapter 7 on, /dev, /proc, /sys and /run are bind-mounted inside $LFS.
# Backing up with those mounted would copy the host's live system, so stop.
for v in dev/pts dev proc sys run; do
    if mountpoint -q "$LFS/$v"; then
        echo "$LFS/$v is mounted. Leave the chroot and unmount the virtual filesystems first."
        exit 1
    fi
done

owner=${SUDO_USER:-root}
dest=$(getent passwd "$owner" | cut -d: -f6)/lfs-backups
mkdir -p "$dest"
out="$dest/idua-$label-$(date +%Y%m%d-%H%M).tar.zst"

excl=(--exclude=./lost+found)
[ "$with_sources" = "--with-sources" ] || excl+=(--exclude=./sources)

echo "Backing up $LFS -> $out"
tar --numeric-owner --xattrs --acls -cpf - "${excl[@]}" -C "$LFS" . | zstd -T0 -10 -q -o "$out"
chown "$owner:" "$dest" "$out"
ls -lh "$out"
