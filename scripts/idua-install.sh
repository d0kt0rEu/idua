#!/bin/bash
# idua-install: install Idua from the online repo (ppr) onto partitions you've
# prepared, from any running Linux (Arch, a live USB, another Idua).
#
#   1. Partitions: an ext4 partition for Idua's root, and an EFI partition
#      (FAT32). Dual-booting: reuse the EFI partition that's already there.
#        mkfs.ext4 /dev/<root>          (only the new root! check the name twice)
#   2. Mount them:
#        mount /dev/<root> /mnt
#        mount --mkdir /dev/<efi> /mnt/boot
#   3. Install:
#        sudo ./idua-install.sh /mnt --user <name> [--hostname idua]
#             [--timezone Europe/Warsaw] [--keymap us] [--locale en_US.UTF-8]
#             [--swap /dev/<swap>] [--no-nvram] [--gpu auto|nvidia|nvidia-580xx|mesa|none]
#
#   --no-nvram  leave this PC's firmware boot menu alone: for a disk that
#               will boot another PC (Limine goes in as the fallback loader)
#   --gpu       the graphics driver (default auto: from this PC's GPUs):
#                 mesa          AMD, Intel, older NVIDIA (nouveau), VMs
#                 nvidia        + NVIDIA 620, for Turing (RTX 20, GTX 16) and newer
#                 nvidia-580xx  + NVIDIA 580, for Maxwell, Pascal (GTX 750 to 10), Volta
#                 none          no graphics stack (a server)
#               Asked on a terminal when auto finds an NVIDIA card.
#
# What it does:
#   - gets pwpm (static) from ppr, after checking the index's signature with
#     openssl against ppr's key below, and the package against the index
#   - lays out the empty system: folders, the /bin -> usr/bin links, the
#     loader link in /lib64, /etc/passwd and /etc/group (LFS 7.5-7.6)
#   - prepares the boot menu: Limine's config on the EFI partition, kept if
#     Limine is already there (its other entries untouched), new otherwise,
#     with an entry for Windows if Windows is on that partition
#   - pwpm -i idua-system --root /mnt: the whole system, from ppr; the
#     kernel's install script writes Idua's Limine entries
#   - the graphics driver (--gpu): Mesa, plus NVIDIA's for NVIDIA cards
#   - /etc/fstab from what's mounted (UUIDs), hostname, locale, keymap, time
#     zone, machine id, systemd presets, CA certificates
#   - puts Limine on the EFI partition and in the firmware's boot menu. If
#     another boot manager is there (Windows, GRUB, systemd-boot...), the
#     firmware's order stays as it was: pick Limine from the firmware's boot
#     menu, or move it up yourself (efibootmgr -o)
#   - asks for root's password and the user's (the user is in wheel: sudo)
#
# UEFI only. Nothing outside /mnt is changed except the EFI partition (Limine
# and its config, kept as limine.conf.bak) and the firmware's boot entries.
set -euo pipefail
# Install scripts run in chroots with this PATH (pwpm before 0.2.4 passes its
# own on): /usr/sbin, where ldconfig is, isn't in Arch's sudo PATH
export PATH=$PATH:/usr/local/sbin:/usr/sbin   # added at the end: your own tools (rustup's cargo) stay first

here=$(dirname "$(readlink -f "$0")")
# shellcheck source=scripts/idua-lib.sh
. "$here/idua-lib.sh"

target="" hostname=idua timezone=UTC keymap=us locale=en_US.UTF-8 user="" swap="" nvram=yes gpu=auto
while [ $# -gt 0 ]; do
    case $1 in
        --hostname) hostname=${2:?}; shift ;;
        --timezone) timezone=${2:?}; shift ;;
        --keymap) keymap=${2:?}; shift ;;
        --locale) locale=${2:?}; shift ;;
        --user) user=${2:?}; shift ;;
        --swap) swap=${2:?}; shift ;;
        --no-nvram) nvram=no ;;
        --gpu) gpu=${2:?}; shift
               case $gpu in auto|nvidia|nvidia-580xx|mesa|none) ;; *) echo "idua-install: --gpu is auto, nvidia, nvidia-580xx, mesa or none"; exit 2 ;; esac ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        -*) echo "idua-install: there's no option $1 (--help lists them)"; exit 2 ;;
        *) [ -z "$target" ] || { echo "idua-install: one target only"; exit 2; }; target=$1 ;;
    esac
    shift
done

say() { printf '\n=== %s ===\n' "$*"; }
die() { echo "idua-install: $*" >&2; exit 1; }

# ---------- checks, before anything changes ----------
[ "$(id -u)" -eq 0 ] || die "run me as root (sudo)"
[ -n "$target" ] || die "where to install? e.g. sudo $0 /mnt --user you"
target=$(readlink -f "$target")
[ "$target" != / ] || die "not onto the running system"
mountpoint -q "$target" || die "$target isn't a mounted partition"
[ "$(findmnt -n -o FSTYPE "$target")" = ext4 ] || die "$target isn't ext4 (Idua's kernel boots ext4 roots without an initramfs)"
[ ! -d "$target/var/lib/pwpm/local" ] || die "$target already has a system (var/lib/pwpm/local): use pwpm there instead"
esp=$target/boot
mountpoint -q "$esp" && [ "$(findmnt -n -o FSTYPE "$esp")" = vfat ] ||
    die "mount the EFI partition at $esp (mount --mkdir /dev/<efi> $esp)"
[ $nvram = no ] || [ -d /sys/firmware/efi ] ||
    die "this PC didn't start in UEFI mode, so its boot menu can't be set: Idua boots with UEFI only (--no-nvram for a disk for another PC)"
[ -f "/usr/share/zoneinfo/$timezone" ] || [ "$timezone" = UTC ] || echo "note: can't check time zone $timezone here; it's checked again inside"
[ -z "$swap" ] || [ "$(blkid -s TYPE -o value "$swap" 2>/dev/null)" = swap ] || die "$swap isn't a swap partition (mkswap it first)"
[[ $locale =~ ^[a-z]{2,3}_[A-Z]{2}\.UTF-8$ ]] || die "locale should look like en_US.UTF-8"
for c in curl openssl tar zstd findmnt blkid sha256sum; do
    command -v "$c" >/dev/null || die "$c is missing on this system"
done

root_dev=$(findmnt -n -o SOURCE "$target")
root_partuuid=${ROOT_PARTUUID:-$(blkid -s PARTUUID -o value "$root_dev" || true)}
[ -n "$root_partuuid" ] || die "$root_dev has no PARTUUID (it must be a GPT partition)"
esp_dev=$(findmnt -n -o SOURCE "$esp")

work=$(mktemp -d)
mounted=()
cleanup() {
    local m
    for m in "${mounted[@]}"; do idua_umount_api "$m"; done
    rm -rf "$work"
}
trap cleanup EXIT

# ---------- 1. pwpm, checked against ppr's key ----------
if [ -n "${PWPM:-}" ]; then
    pwpm=$PWPM
else
    say "getting pwpm from ppr"
    pwpm=$(idua_get_pwpm "$work") || die "no pwpm"
    echo "pwpm: from ppr (signature and sha256 checked)"
fi

# ---------- 2. the empty system (LFS 4.2, 5.5, 7.5, 7.6) ----------
say "laying out $target"
idua_layout "$target"
cd "$target"

# The kernel filesystems, for the packages' install scripts (chroot)
idua_mount_api "$target"
mounted+=("$target")

# ---------- 3. the boot menu's config, before the kernel's script needs it ----------
say "Limine's config on the EFI partition ($esp_dev)"
conf=""
for c in EFI/BOOT/limine.conf EFI/limine/limine.conf boot/limine/limine.conf boot/limine.conf limine/limine.conf limine.conf; do
    [ -f "$esp/$c" ] && { conf=$esp/$c; break; }
done
if [ -n "$conf" ]; then
    echo "Limine is set up already: Idua's entries go into ${conf#"$esp"/} (the rest stays)"
    cp "$conf" "$conf.bak"
else
    # limine/limine.conf: found both by EFI/limine/BOOTX64.EFI and by the
    # fallback EFI/BOOT/BOOTX64.EFI (Limine's search order)
    conf=$esp/limine/limine.conf
    mkdir -p "$esp/limine"
    {
        echo "timeout: 5"
        echo "# Written by idua-install. Idua's entries come from idua-kernel."
        if [ -f "$esp/EFI/Microsoft/Boot/bootmgfw.efi" ]; then
            echo
            echo "/Windows"
            echo "    protocol: efi"
            echo "    path: boot():/EFI/Microsoft/Boot/bootmgfw.efi"
        fi
    } > "$conf"
    echo "new config: limine/limine.conf$([ -f "$esp/EFI/Microsoft/Boot/bootmgfw.efi" ] && echo ", with Windows")"
fi

# ---------- 4. the system ----------
say "installing idua-system from ppr"
# Read by idua-kernel inside the chroot (pwpm passes its environment on)
export ESP=/boot LIMINE_CONF=/boot/${conf#"$esp"/} ROOT_PARTUUID=$root_partuuid
"$pwpm" -i idua-system --root "$target" --progress bars

# ---------- 4b. the graphics driver ----------
# What each display controller (PCI class 03) wants. NVIDIA by device ID:
# 0x1e00 and up is Turing and newer (open modules, 620); 0x1340 to 0x1dff
# Maxwell, Pascal and Volta (580, the last for them); older: nouveau (Mesa).
gpu_detect() {
    local d v id best=mesa
    for d in /sys/bus/pci/devices/*; do
        case $(cat "$d/class") in 0x03*) ;; *) continue ;; esac
        v=$(cat "$d/vendor") id=$(( $(cat "$d/device") ))
        case $v in
            0x10de) if [ $id -ge $((0x1e00)) ]; then best=nvidia
                    elif [ $id -ge $((0x1340)) ] && [ $best != nvidia ]; then best=nvidia-580xx; fi ;;
        esac
        echo "  $(basename "$d"): $(case $v in 0x10de) echo NVIDIA;; 0x1002) echo AMD;; 0x8086) echo Intel;; *) echo "vendor $v";; esac) $(cat "$d/device")" >&2
    done
    echo $best
}
say "graphics"
if [ "$gpu" = auto ]; then
    gpu=$(gpu_detect)
    if [ "$gpu" != mesa ] && [ -t 0 ]; then
        read -r -p "Install NVIDIA's driver ($gpu)? [Y/n, or m for Mesa's nouveau only] " a
        case $a in n|N|m|M) gpu=mesa ;; esac
    fi
fi
case $gpu in
    none)         gpu_pkgs=() ;;
    mesa)         gpu_pkgs=(mesa vulkan-loader) ;;
    nvidia)       gpu_pkgs=(mesa vulkan-loader nvidia-open) ;;
    nvidia-580xx) gpu_pkgs=(mesa vulkan-loader nvidia-580xx) ;;
esac
if [ ${#gpu_pkgs[@]} -gt 0 ]; then
    echo "driver: $gpu (${gpu_pkgs[*]})"
    "$pwpm" -i "${gpu_pkgs[@]}" --root "$target" --progress bars ||
        echo "  ✗ the graphics packages didn't install (not built in ppr yet?): later, inside Idua: sudo pwpm -i ${gpu_pkgs[*]}"
fi

# ---------- 5. settings ----------
say "settings"
fs_line() { # <mountpoint> <fstab mountpoint> <options> <dump> <pass>
    printf 'UUID=%-38s %-12s %-6s %-48s %s %s\n' "$(blkid -s UUID -o value "$(findmnt -n -o SOURCE "$1")")" \
        "$2" "$(findmnt -n -o FSTYPE "$1")" "$3" "$4" "$5"
}
{
    echo "# /etc/fstab, written by idua-install"
    echo "# <file system>                              <mount point> <type> <options>                                       <dump> <pass>"
    fs_line "$target" / defaults 1 1
    fs_line "$esp" /boot noauto,x-systemd.automount,fmask=0077,dmask=0077 0 2
    [ -z "$swap" ] || printf 'UUID=%-38s %-12s %-6s %-48s %s %s\n' "$(blkid -s UUID -o value "$swap")" swap swap pri=1 0 0
} > etc/fstab
echo "$hostname" > etc/hostname
echo "LANG=$locale" > etc/locale.conf
printf 'KEYMAP=%s\nFONT=Lat2-Terminus16\n' "$keymap" > etc/vconsole.conf
in_idua() {
    # IDUA_INSTALL_DRY_CHROOT=1 only prints these commands (for testing the
    # installer without a real system in the target)
    if [ -n "${IDUA_INSTALL_DRY_CHROOT:-}" ]; then echo "[in Idua] $*"; return 0; fi
    chroot "$target" /usr/bin/env -i HOME=/root TERM="${TERM:-linux}" PATH=/usr/bin:/usr/sbin "$@"
}
in_idua test -f "/usr/share/zoneinfo/$timezone" || die "no time zone $timezone in /usr/share/zoneinfo"
ln -sf "../usr/share/zoneinfo/$timezone" etc/localtime
in_idua localedef -i "${locale%.UTF-8}" -f UTF-8 "$locale"
in_idua systemd-machine-id-setup
in_idua systemctl preset-all
in_idua pwconv
in_idua grpconv
in_idua make-ca -g || echo "note: no certificates yet (no network?): run make-ca -g once Idua is online"

# ---------- 6. Limine on the EFI partition, and in the firmware's menu ----------
say "Limine"
install -D -m644 usr/share/limine/BOOTX64.EFI "$esp/EFI/limine/BOOTX64.EFI"
# Other boot managers: EFI programs in their own folders (Microsoft/Boot,
# grub, systemd...), or a fallback loader that isn't Limine
others=$(cd "$esp/EFI" && find . -mindepth 2 -maxdepth 3 -iname '*.efi' ! -ipath './limine/*' ! -ipath './BOOT/*' -printf '%h\n' | sed 's|^\./||' | sort -u | tr '\n' ' ')
fallback=$esp/EFI/BOOT/BOOTX64.EFI
if [ -e "$fallback" ] && ! cmp -s "$fallback" usr/share/limine/BOOTX64.EFI; then
    others="${others}BOOT (fallback loader)"
fi
if [ ! -e "$fallback" ]; then
    install -D -m644 usr/share/limine/BOOTX64.EFI "$fallback"
    echo "Limine is also the fallback loader (EFI/BOOT/BOOTX64.EFI)"
fi
if [ $nvram = no ]; then
    echo "--no-nvram: this PC's boot menu is untouched; the disk boots through EFI/BOOT/BOOTX64.EFI$([ -n "$others" ] && echo " (if that's Limine: another loader was there)")"
elif in_idua efibootmgr | grep -q 'Limine'; then
    echo "the firmware already has a Limine entry"
else
    disk=/dev/$(lsblk -n -o PKNAME "$esp_dev" | head -n1)
    part=$(cat "/sys/class/block/${esp_dev##*/}/partition")
    order=$(in_idua efibootmgr | sed -n 's/^BootOrder: //p')
    in_idua efibootmgr --create --disk "$disk" --part "$part" --label Limine --loader '\EFI\limine\BOOTX64.EFI' >/dev/null
    if [ -n "$others" ] && [ -n "$order" ]; then
        # Another boot manager is there: it stays first (Limine goes last)
        new=$(in_idua efibootmgr | sed -n 's/^Boot\([0-9A-F]\{4\}\)\* Limine.*/\1/p' | head -n1)
        in_idua efibootmgr -o "$order,$new" >/dev/null
        echo "other boot managers on the EFI partition (${others}): their order is kept, Limine is last"
        echo "  start Idua from the firmware's boot menu, or make Limine first: efibootmgr -o $new,$order"
    else
        echo "Limine is the first entry in the firmware's boot menu"
    fi
fi

# ---------- 7. passwords ----------
say "users"
echo "root's password:"
until in_idua passwd root; do :; done
if [ -n "$user" ]; then
    in_idua useradd -m -G wheel -s /bin/bash "$user"
    echo "$user's password (sudo works for $user):"
    until in_idua passwd "$user"; do :; done
fi

# ---------- done ----------
ln -sf ../run/systemd/resolve/stub-resolv.conf etc/resolv.conf
cd /
say "done"
echo "Idua is installed on $root_dev. Boot entries (in ${conf#"$esp"/}):"
sed -n '/^# >>> Idua/,/^# <<< Idua/p' "$conf" | grep '^/' || echo "  (none: run idua-kernel install inside Idua)"
echo "Unmount with: umount -R $target   then reboot."
