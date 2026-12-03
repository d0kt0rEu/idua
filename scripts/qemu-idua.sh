#!/bin/bash
# Boot Idua in a QEMU virtual machine, from a copy of /mnt/lfs.
#   sudo ~/idua/scripts/qemu-idua.sh                 refresh the copy, boot it
#   sudo ~/idua/scripts/qemu-idua.sh --no-sync       boot the copy as it is
#   sudo ~/idua/scripts/qemu-idua.sh -- quiet        extra kernel options after --
#
# For trying changes without rebooting the PC. The real partition is never
# booted or written: the VM gets its own disk image, refreshed from /mnt/lfs
# each time (rsync copies only what changed, then mkfs.ext4 -d builds the
# image from that copy). /sources (tarballs, packages) is left out.
# Needs on Arch: sudo pacman -S --needed qemu-base rsync
#
# The VM's console is this terminal (a serial port), so you can copy its
# output. Log in as root. Leave with `poweroff`, or Ctrl-A then X to kill it.
#
# What a VM can't show: your real GPUs, NVMe and firmware. Boot times for
# systemd and the kernel's own work are comparable; final numbers come from
# a real boot.
set -euo pipefail

LFS=${LFS:-/mnt/lfs}
home=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
VMDIR=${VMDIR:-$home/idua-vm}     # the copy (root/) and the image (idua.img)
SIZE=${SIZE:-12G}                 # the image is sparse: it only uses what's in it
CPUS=${CPUS:-4}
MEM=${MEM:-4G}

sync=yes
if [ "${1:-}" = --no-sync ]; then sync=no; shift; fi
if [ "${1:-}" = -- ]; then shift; fi
extra="$*"

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
command -v qemu-system-x86_64 >/dev/null || { echo "QEMU is missing: sudo pacman -S --needed qemu-base"; exit 1; }
mkdir -p "$VMDIR"

if [ $sync = yes ]; then
    command -v rsync >/dev/null || { echo "rsync is missing: sudo pacman -S --needed rsync"; exit 1; }
    mountpoint -q "$LFS" || { echo "$LFS is not mounted: sudo ~/idua/scripts/mount-lfs.sh"; exit 1; }
    echo "=== copying $LFS (changes only) ==="
    # -x: stay on Idua's partition (skips the chroot's /dev, /proc, ... mounts)
    rsync -aHAX -x --delete --info=stats1 \
          --exclude=/sources/ --exclude=/lost+found/ \
          "$LFS/" "$VMDIR/root/"
    # The VM has one virtio disk, /dev/vda: no EFI partition and no swap, so
    # it gets its own fstab (or systemd would wait 90 s for those devices).
    cat > "$VMDIR/root/etc/fstab" << "EOF"
# /etc/fstab for the QEMU copy (written by qemu-idua.sh)
/dev/vda   /   ext4   defaults   1 1
EOF
    echo "=== building the disk image ==="
    rm -f "$VMDIR/idua.img"
    # lazy_*_init=0: zero the inode tables and journal now, not in the
    # background after the first mount (that would slow the VM's first boot
    # with disk writes no real install has)
    mkfs.ext4 -q -F -L idua-vm -E lazy_itable_init=0,lazy_journal_init=0 \
              -d "$VMDIR/root" "$VMDIR/idua.img" "$SIZE"
fi
[ -f "$VMDIR/idua.img" ] || { echo "No image yet: run without --no-sync first."; exit 1; }

# The newest Idua kernel in the copy
kver=$(find "$VMDIR/root/usr/lib/modules" -mindepth 1 -maxdepth 1 -name '*-idua' -printf '%f\n' | sort -V | tail -n 1)
kernel=$VMDIR/root/usr/lib/modules/$kver/vmlinuz
[ -f "$kernel" ] || { echo "No Idua kernel in the copy."; exit 1; }

echo "=== booting kernel $kver (Ctrl-A then X kills the VM) ==="
kvm=()
if [ -w /dev/kvm ]; then kvm=(-enable-kvm -cpu host); else echo "(no /dev/kvm: this will be slow)"; fi
exec qemu-system-x86_64 "${kvm[@]}" \
    -smp "$CPUS" -m "$MEM" \
    -drive file="$VMDIR/idua.img",format=raw,if=virtio \
    -nic user,model=virtio-net-pci \
    -kernel "$kernel" \
    -append "root=/dev/vda rw rootwait console=ttyS0 $extra" \
    -nographic
