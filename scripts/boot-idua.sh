#!/bin/bash
# Put Idua's kernel on the EFI partition and add Idua to the Limine menu.
# Run on Arch, as root, after ch10.sh:   sudo ~/idua/scripts/boot-idua.sh
#
# This machine's Limine belongs to Arch: it lives on the EFI partition Arch
# mounts at /boot, with its menu in /boot/EFI/BOOT/limine.conf (written by
# hand, no hook regenerates it). This script only adds or updates one block
# in that file, between "# >>> Idua" and "# <<< Idua", and keeps a backup
# of the file each time. Everything else in it stays exactly as it was.
set -euo pipefail

# ---------- this machine ----------
LFS=${LFS:-/mnt/lfs}
ESP=/boot                                          # nvme0n1p1, Arch mounts it here
LIMINE_CONF=$ESP/EFI/BOOT/limine.conf
ROOT_PARTUUID=e07a03cb-24af-4bf8-9d8b-0582148eeac8  # nvme1n1p6, Idua's root
# Without an initramfs the kernel finds its root by PARTUUID (not UUID), and
# rootwait lets it wait for the NVMe drive to show up.
CMDLINE="root=PARTUUID=$ROOT_PARTUUID ro rootwait"
# The main entry boots quiet (only errors on screen); the fallback shows
# everything, with GPU drivers off and the EFI framebuffer console only, for
# when a graphics driver leaves the screen black or a boot needs debugging.
SAFE_GRAPHICS="modprobe.blacklist=nouveau,amdgpu,i915,xe"

# The Idua block for limine.conf, for kernel $1
idua_entry() {
    cat << EOF
# >>> Idua (written by ~/idua/scripts/boot-idua.sh; changes here get replaced)
/Idua Linux
    comment: Idua • kernel $1
    protocol: linux
    path: boot():/idua/vmlinuz-$1
    cmdline: $CMDLINE quiet

/Idua Linux (safe graphics)
    comment: Idua • kernel $1, GPU drivers off
    protocol: linux
    path: boot():/idua/vmlinuz-$1
    cmdline: $CMDLINE $SAFE_GRAPHICS
# <<< Idua
EOF
}

# put_entry <limine.conf> <kernel version>: replace the Idua block, or add it
# at the end; write the result next to the file, then rename it into place.
put_entry() {
    local conf=$1 kver=$2 new
    new=$conf.idua-new
    awk '/^# >>> Idua/ { skip = 1 } !skip { print } /^# <<< Idua/ { skip = 0 }' "$conf" > "$new"
    # one blank line before the block, none piling up at the end
    sed -i -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' "$new"
    { echo; idua_entry "$kver"; } >> "$new"
    mv "$new" "$conf"
}

[ "$(id -u)" -eq 0 ] || { echo "Run me with sudo."; exit 1; }
mountpoint -q "$ESP" || { echo "$ESP isn't mounted: that's where Arch keeps the EFI partition."; exit 1; }
[ -f "$LIMINE_CONF" ] || { echo "No $LIMINE_CONF: has Limine moved?"; exit 1; }

# The root partition must really be the one mounted at $LFS
dev=$(findmnt -n -o SOURCE "$LFS") || { echo "$LFS isn't mounted."; exit 1; }
got=$(blkid -s PARTUUID -o value "$dev")
if [ "$got" != "$ROOT_PARTUUID" ]; then
    echo "$LFS is $dev with PARTUUID $got, but the boot entry would use $ROOT_PARTUUID. Stopping."
    exit 1
fi

# The newest Idua kernel that ch10.sh installed
kver=$(find "$LFS/usr/lib/modules" -mindepth 1 -maxdepth 1 -name '*-idua*' -printf '%f\n' | sort -V | tail -n 1)
[ -n "$kver" ] && [ -f "$LFS/usr/lib/modules/$kver/vmlinuz" ] ||
    { echo "No Idua kernel in $LFS/usr/lib/modules: run ch10.sh in the chroot first."; exit 1; }

install -v -D -m644 "$LFS/usr/lib/modules/$kver/vmlinuz" "$ESP/idua/vmlinuz-$kver"
cp -v "$LIMINE_CONF" "$LIMINE_CONF.bak-$(date +%Y%m%d-%H%M%S)"
put_entry "$LIMINE_CONF" "$kver"
sync

echo
echo "Limine's menu now has these Idua entries (Arch's and Windows' are untouched):"
sed -n '/^# >>> Idua/,/^# <<< Idua/p' "$LIMINE_CONF"
echo
echo "EFI partition: $(df -h --output=avail "$ESP" | tail -n 1 | tr -d ' ') free"
