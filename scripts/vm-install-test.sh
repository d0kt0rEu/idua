#!/bin/bash
# Try idua-install.sh for real, on a virtual disk, and boot the result in a
# UEFI virtual machine. Nothing on the PC's own disks or firmware is touched.
#   sudo ~/idua/scripts/vm-install-test.sh            new disk, install, boot it
#   sudo ~/idua/scripts/vm-install-test.sh --boot     boot the disk from last time
#
# The disk (20 GB, sparse: it only takes what's written) has a 512 MB EFI
# partition and an ext4 root, like a real install. idua-install runs with
# --no-nvram, so this PC's firmware boot menu stays as it is: the VM boots
# the disk through its fallback loader (EFI/BOOT/BOOTX64.EFI), which is
# Limine. The VM has its own firmware (OVMF), and a window for its screen.
#
# Needs on Arch: sudo pacman -S --needed qemu-desktop edk2-ovmf dosfstools
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
home=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
VMDIR=${VMDIR:-$home/idua-vm/install-test}
disk=$VMDIR/disk.img
vars=$VMDIR/OVMF_VARS.fd

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
code=""
for c in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/edk2-ovmf/x64/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE.fd; do
    [ -f "$c" ] && { code=$c; break; }
done
[ -n "$code" ] || { echo "No OVMF firmware: sudo pacman -S --needed edk2-ovmf"; exit 1; }
command -v qemu-system-x86_64 >/dev/null || { echo "QEMU is missing: sudo pacman -S --needed qemu-desktop"; exit 1; }

if [ "${1:-}" != --boot ]; then
    command -v mkfs.vfat >/dev/null || { echo "mkfs.vfat is missing: sudo pacman -S --needed dosfstools"; exit 1; }
    mkdir -p "$VMDIR"
    rm -f "$disk"
    truncate -s 20G "$disk"
    printf 'label: gpt\nsize=512MiB, type=U, name="EFI"\ntype=L, name="Idua"\n' | sfdisk -q "$disk"
    loop=$(losetup --find --show --partscan "$disk")
    mnt=$(mktemp -d)
    done_=no
    cleanup() {
        umount -R "$mnt" 2>/dev/null || true
        rmdir "$mnt" 2>/dev/null || true
        losetup -d "$loop" 2>/dev/null || true
        [ $done_ = yes ] || echo "The install stopped; the disk is left in $VMDIR."
    }
    trap cleanup EXIT
    udevadm settle 2>/dev/null || sleep 1
    mkfs.vfat -F 32 -n EFI "${loop}p1" >/dev/null
    mkfs.ext4 -q -L idua "${loop}p2"
    mount "${loop}p2" "$mnt"
    mount --mkdir "${loop}p1" "$mnt/boot"
    "$here/idua-install.sh" "$mnt" --no-nvram --user "${SUDO_USER:-idua}" --hostname idua-vm
    done_=yes
    cleanup
    trap - EXIT
    cp "${code/CODE/VARS}" "$vars"
    chown -R "${SUDO_USER:-root}:" "$VMDIR"
fi

[ -f "$disk" ] || { echo "No disk yet: run me without --boot first."; exit 1; }
[ -f "$vars" ] || cp "${code/CODE/VARS}" "$vars"
echo "Booting the installed disk (close the window to stop it)."
exec qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4G \
    -drive if=pflash,format=raw,readonly=on,file="$code" \
    -drive if=pflash,format=raw,file="$vars" \
    -drive file="$disk",format=raw,if=virtio \
    -nic user,model=virtio-net-pci \
    -device virtio-vga
