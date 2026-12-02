# shellcheck shell=bash
# Source this, don't run it:   source ~/idua/scripts/lfs-env.sh
#
# Sets the two things the LFS book assumes in every root shell (chapter 2.6):
#   LFS   where the new system is mounted
#   umask 022 so new files are rw-r--r-- and new dirs rwxr-xr-x
#
# Tip: `sudo -E` keeps LFS for one command, or open a root shell with
# `sudo -i` and source this file there.

export LFS=/mnt/lfs
umask 022

echo "LFS=$LFS  umask=$(umask)"
if mountpoint -q "$LFS"; then
    echo "$LFS is mounted: $(findmnt -no SOURCE "$LFS")"
else
    echo "$LFS is NOT mounted yet. Run: sudo ~/idua/scripts/mount-lfs.sh"
fi
