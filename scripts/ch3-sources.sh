#!/bin/bash
# LFS chapter 3: download every source package and check it against the book's md5sums.
# Run as root with LFS set:   sudo LFS=/mnt/lfs ~/idua/scripts/ch3-sources.sh
#
# Safe to re-run: wget --continue skips finished files and resumes partial ones.
set -euo pipefail

BOOK=https://www.linuxfromscratch.org/lfs/view/13.1-systemd
LFS=${LFS:?LFS is not set. Use: sudo LFS=/mnt/lfs $0}

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted. Run mount-lfs.sh first."; exit 1; }
umask 022

# 3.1: a sources dir that anyone can write to, but only the owner can delete from (sticky bit).
mkdir -pv "$LFS/sources"
chmod -v a+wt "$LFS/sources"
cd "$LFS/sources"

# The book's two lists: what to download, and the checksum of each file.
wget -nv -N "$BOOK/wget-list-systemd" "$BOOK/md5sums"

wget --input-file=wget-list-systemd --continue --directory-prefix="$LFS/sources" || \
    echo "Some downloads failed; the md5 check below will name them."

echo
echo "=== Checking md5sums ==="
if md5sum -c --quiet md5sums; then
    echo "OK: all $(grep -c . md5sums) files match the book."
else
    echo
    echo "Files above FAILED or are missing. Usually a dead mirror:"
    echo "  find the file on https://www.linuxfromscratch.org/lfs/mirrors.html, download it"
    echo "  into $LFS/sources, and run this script again."
    exit 1
fi

# 3.1: files downloaded by root should belong to root, not a random UID from the tarball host.
chown root:root "$LFS"/sources/*
du -sh "$LFS/sources"
