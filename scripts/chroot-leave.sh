#!/bin/bash
# Unmount the chroot's virtual file systems (LFS 13.1-systemd, chapter 7.13).
#   exit                                  (leave the chroot first)
#   sudo ~/idua/scripts/chroot-leave.sh
#
# Needed before a backup (backup-lfs.sh refuses while they're mounted) and
# before unmounting /mnt/lfs. chroot-enter.sh mounts them again.
set -uo pipefail

LFS=/mnt/lfs
[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }

mountpoint -q $LFS/dev/shm && umount -v $LFS/dev/shm
for m in dev/pts sys proc run dev; do
    mountpoint -q "$LFS/$m" && umount -v "$LFS/$m"
done

# Anything still mounted under $LFS (apart from $LFS itself)?
left=$(findmnt -rn -o TARGET | grep "^$LFS/" || true)
if [ -n "$left" ]; then
    echo "Still mounted (is a shell still inside the chroot?):"
    echo "$left"
    exit 1
fi
echo "All virtual file systems unmounted."
