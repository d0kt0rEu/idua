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
#             [--swap /dev/<swap>] [--no-nvram]
#
#   --no-nvram  leave this PC's firmware boot menu alone: for a disk that
#               will boot another PC (Limine goes in as the fallback loader)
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

# ppr's public key (the same as idua-base's /usr/share/pwpm/keys/ppr.pub)
PPR_KEY=a2d3a255fb4aaa17b95723c973e2b556cc7c27e38420908ed44282cceb8ba309
INDEX_URL=${INDEX_URL:-https://raw.githubusercontent.com/d0kt0rEu/ppr/main/x86_64/index.toml}

target="" hostname=idua timezone=UTC keymap=us locale=en_US.UTF-8 user="" swap="" nvram=yes
while [ $# -gt 0 ]; do
    case $1 in
        --hostname) hostname=${2:?}; shift ;;
        --timezone) timezone=${2:?}; shift ;;
        --keymap) keymap=${2:?}; shift ;;
        --locale) locale=${2:?}; shift ;;
        --user) user=${2:?}; shift ;;
        --swap) swap=${2:?}; shift ;;
        --no-nvram) nvram=no ;;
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
    for ((i = ${#mounted[@]} - 1; i >= 0; i--)); do
        m=${mounted[i]}
        umount -R "$m" 2>/dev/null || umount -lR "$m" 2>/dev/null || true
    done
    rm -rf "$work"
}
trap cleanup EXIT

# ---------- 1. pwpm, checked against ppr's key ----------
unhex() { printf '%b' "$(sed 's/../\\x&/g' <<< "$1")"; }
if [ -n "${PWPM:-}" ]; then
    pwpm=$PWPM
else
    say "getting pwpm from ppr"
    curl -fsSL "$INDEX_URL" -o "$work/index.toml"
    read -r _ _ alg _ sig < <(head -n1 "$work/index.toml")
    [ "$alg" = ed25519 ] || die "the index isn't signed"
    tail -n +2 "$work/index.toml" > "$work/body"
    unhex "302a300506032b6570032100$PPR_KEY" > "$work/key.der"
    unhex "$sig" > "$work/sig"
    openssl pkeyutl -verify -pubin -keyform DER -inkey "$work/key.der" -rawin \
        -in "$work/body" -sigfile "$work/sig" >/dev/null ||
        die "the index's signature doesn't match ppr's key: stopping"
    files=$(awk -F'"' '/^files = /{ print $2; exit }' "$work/body")
    read -r file sha < <(awk -F'"' '/^\[\[package\]\]/ { n = "" } /^name = / { n = $2 }
        n == "pwpm" && /^file = / { f = $2 } n == "pwpm" && /^sha256 = / { s = $2 }
        END { print f, s }' "$work/body")
    [ -n "$file" ] && [ -n "$sha" ] || die "ppr has no pwpm"
    curl -fsSL "$files/$file" -o "$work/$file"
    echo "$sha  $work/$file" | sha256sum -c --quiet || die "$file doesn't match the index: stopping"
    tar --zstd -xf "$work/$file" -C "$work" usr/bin/pwpm
    pwpm=$work/usr/bin/pwpm
    echo "pwpm: $file (signature and sha256 checked)"
fi

# ---------- 2. the empty system (LFS 4.2, 5.5, 7.5, 7.6) ----------
say "laying out $target"
cd "$target"
mkdir -p usr/{bin,lib,sbin} lib64
for d in bin lib sbin; do [ -e "$d" ] || ln -s "usr/$d" "$d"; done
for l in ld-linux-x86-64.so.2 ld-lsb-x86-64.so.3; do
    [ -e "lib64/$l" ] || [ -L "lib64/$l" ] || ln -s ../lib/ld-linux-x86-64.so.2 "lib64/$l"
done
mkdir -p {boot,home,mnt,opt,srv,dev,proc,sys,run} etc/{opt,sysconfig} usr/lib/firmware media/{floppy,cdrom}
mkdir -p usr/{,local/}{include,src} usr/lib/locale usr/local/{bin,lib,sbin}
mkdir -p usr/{,local/}share/{color,dict,doc,info,locale,man,misc,terminfo,zoneinfo}
mkdir -p usr/{,local/}share/man/man{1..8} var/{cache,local,log,mail,opt,spool} var/lib/{color,misc,locate}
[ -e var/run ] || ln -s /run var/run
[ -e var/lock ] || ln -s /run/lock var/lock
install -d -m 0750 root
install -d -m 1777 tmp var/tmp
[ -e etc/mtab ] || ln -s /proc/self/mounts etc/mtab
cat > etc/passwd << "EOF"
root:x:0:0:root:/root:/bin/bash
bin:x:1:1:bin:/dev/null:/usr/bin/false
daemon:x:6:6:Daemon User:/dev/null:/usr/bin/false
messagebus:x:18:18:D-Bus Message Daemon User:/run/dbus:/usr/bin/false
systemd-journal-gateway:x:73:73:systemd Journal Gateway:/:/usr/bin/false
systemd-journal-remote:x:74:74:systemd Journal Remote:/:/usr/bin/false
systemd-journal-upload:x:75:75:systemd Journal Upload:/:/usr/bin/false
systemd-network:x:76:76:systemd Network Management:/:/usr/bin/false
systemd-resolve:x:77:77:systemd Resolver:/:/usr/bin/false
systemd-timesync:x:78:78:systemd Time Synchronization:/:/usr/bin/false
systemd-coredump:x:79:79:systemd Core Dumper:/:/usr/bin/false
uuidd:x:80:80:UUID Generation Daemon User:/dev/null:/usr/bin/false
systemd-oom:x:81:81:systemd Out Of Memory Daemon:/:/usr/bin/false
nobody:x:65534:65534:Unprivileged User:/dev/null:/usr/bin/false
EOF
cat > etc/group << "EOF"
root:x:0:
bin:x:1:daemon
sys:x:2:
kmem:x:3:
tape:x:4:
tty:x:5:
daemon:x:6:
floppy:x:7:
disk:x:8:
lp:x:9:
dialout:x:10:
audio:x:11:
video:x:12:
utmp:x:13:
clock:x:14:
cdrom:x:15:
adm:x:16:
messagebus:x:18:
systemd-journal:x:23:
input:x:24:
mail:x:34:
kvm:x:61:
systemd-journal-gateway:x:73:
systemd-journal-remote:x:74:
systemd-journal-upload:x:75:
systemd-network:x:76:
systemd-resolve:x:77:
systemd-timesync:x:78:
systemd-coredump:x:79:
uuidd:x:80:
systemd-oom:x:81:
wheel:x:97:
users:x:999:
nogroup:x:65534:
EOF
touch var/log/{btmp,lastlog,faillog,wtmp}
chgrp 13 var/log/lastlog
chmod 664 var/log/lastlog
chmod 600 var/log/btmp
# pwpm trusts ppr's key from the start (idua-base ships it again in /usr)
install -D -m644 /dev/null etc/pwpm/keys/ppr.pub
echo "$PPR_KEY" > etc/pwpm/keys/ppr.pub
# Name lookups for the install scripts (make-ca downloads the certificate
# list); replaced by the systemd-resolved link at the end
cp -L /etc/resolv.conf etc/resolv.conf

# The kernel filesystems, for the packages' install scripts (chroot)
mount -t proc proc "$target/proc"; mounted+=("$target/proc")
mount --rbind /sys "$target/sys"; mount --make-rslave "$target/sys"; mounted+=("$target/sys")
mount --rbind /dev "$target/dev"; mount --make-rslave "$target/dev"; mounted+=("$target/dev")
mount -t tmpfs tmpfs "$target/run"; mounted+=("$target/run")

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
