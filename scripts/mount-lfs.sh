#!/bin/bash
# Mount the Idua partition at /mnt/lfs (LFS chapter 2.7).
# Run as root:  sudo ~/idua/scripts/mount-lfs.sh
#
# It finds the partition by its filesystem label "idua" (set by mkfs.ext4 -L idua),
# so you never have to type /dev/nvme... here and can't mount the wrong disk.
set -euo pipefail

LFS=${LFS:-/mnt/lfs}
DEV=/dev/disk/by-label/idua

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
[ -e "$DEV" ] || { echo "No filesystem labelled 'idua' found. Did step 3 (mkfs.ext4 -L idua) run?"; exit 1; }

if mountpoint -q "$LFS"; then
    echo "$LFS already mounted from $(findmnt -no SOURCE "$LFS")"
    exit 0
fi

mkdir -pv "$LFS"
mount -v -t ext4 "$DEV" "$LFS"
# The book: the root of the LFS fs must be owned by root with mode 755.
chown root:root "$LFS"
chmod 755 "$LFS"
df -h "$LFS"
