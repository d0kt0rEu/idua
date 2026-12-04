#!/bin/bash
# LFS 13.1-systemd chapter 10 (making the system bootable), run INSIDE the chroot.
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter10/
#
#   sudo ~/idua/scripts/chroot-enter.sh     (on Arch: enters the chroot)
#   /sources/ch10.sh                        (inside the chroot)
#   exit, then on Arch: sudo ~/idua/scripts/boot-idua.sh
#
# 10.2 /etc/fstab: this machine's partitions, written live (like ch9's hostname).
# 10.3 the kernel: a generic Idua kernel, packed as the pwpm package "linux".
#      Its config is `make defconfig` plus the fragments in ~/idua/kernel/
#      (chroot-enter.sh copies them to /sources/idua-kernel/). The kernel and
#      its modules go in /usr/lib/modules/<version>/, the way Arch does it;
#      boot-idua.sh copies the kernel to the EFI partition.
# 10.4 GRUB: not used. Idua boots with Limine (boot-idua.sh, on Arch).
#
# Safe to run again: the kernel is rebuilt only if this release (KREL) isn't
# installed yet, or with REBUILD=1.
set -euo pipefail

# ---------- this machine (from lsblk -f on Arch) ----------
ROOT_UUID=f0c8793f-51ad-43e4-a679-5f3420119f49     # nvme1n1p6, ext4, Idua's root
ESP_UUID=2271-2453                                 # nvme0n1p1, the EFI partition Arch shares
SWAP_UUID=6e6a69f5-b139-4b37-95df-e599bbd653a5     # nvme0n1p2, Arch's swap, shared
                                                   # (fine while neither system hibernates)

KVER_BASE=7.1.8
# CONFIG_LOCALVERSION="-idua" (base.config), then LOCALVERSION=-$KREL: each
# build of the kernel has its own name, so its own modules folder. A kernel
# and modules from two different builds can't be mixed (with one name for
# all of them, an EFI partition left with an older kernel crashed loading
# the newer modules).
KREL=8                         # the package release: 8 = release in the version name, 7 = linux-headers, 6 = containers
KVER=$KVER_BASE-idua-$KREL
SBU=21.1
LOGS=/sources/ch10-logs
# shellcheck disable=SC2034  # PKGS and STAGE are used by pack() from ch8.sh
PKGS=/sources/packages
STAGE=/sources/pkg
FRAGS=/sources/idua-kernel

# ---------- are we really inside the chroot? (see ch7.sh) ----------
inside=no
if root1=$(stat -c %d:%i /proc/1/root/. 2>/dev/null); then
    [ "$(stat -c %d:%i /)" != "$root1" ] && inside=yes
elif [ -d /sources/ch6-logs ] && [ ! -e /mnt/lfs/sources ]; then
    inside=yes
fi
if [ "$inside" != yes ] || ! pwpm -l 2>/dev/null | grep '^idua-base ' >/dev/null; then
    echo "Refusing to run: this is not the LFS chroot (or chapter 9 isn't done)."
    exit 1
fi
[ "$(id -u)" -eq 0 ] || { echo "Run me as root inside the chroot."; exit 1; }
command -v idua-kernel >/dev/null ||
    { echo "idua-kernel is missing: the kernel package needs idua-base 4-5 or newer (/sources/install-recipe.sh idua-base)"; exit 1; }
for f in base boot hw perf containers; do
    [ -e "$FRAGS/$f.config" ] || { echo "Missing $FRAGS/$f.config: re-enter with chroot-enter.sh, which copies ~/idua/kernel in."; exit 1; }
done
mkdir -p "$LOGS"

# ---------- 10.2 /etc/fstab ----------
# The EFI partition is mounted at /boot when something opens it
# (x-systemd.automount), and only root can read it, as systemd recommends.
cat > /etc/fstab << EOF
# Begin /etc/fstab

# file system                               mount-point  type   options                                          dump  fsck
#                                                                                                                      order

UUID=$ROOT_UUID   /            ext4   defaults                                          1     1
UUID=$ESP_UUID                               /boot        vfat   noauto,x-systemd.automount,fmask=0077,dmask=0077  0     2
UUID=$SWAP_UUID   swap         swap   pri=1                                             0     0

# End /etc/fstab
EOF
mkdir -p /boot
echo "wrote /etc/fstab"

# ---------- 10.3 the kernel ----------
if pwpm -l | grep -x "linux $KVER_BASE-$KREL" >/dev/null && [ -z "${REBUILD:-}" ]; then
    echo "linux $KVER_BASE-$KREL is installed already (REBUILD=1 to build it again)"
else
    log=$LOGS/linux-$KVER_BASE.log
    printf '▸ 10.3  linux-%s        building... (log: %s)\n' "$KVER_BASE" "$log"
    start=$EPOCHREALTIME
    if ! (
        set -e
        cd /sources
        rm -rf "linux-$KVER_BASE"
        tar -xf "linux-$KVER_BASE.tar.xz"
        cd "linux-$KVER_BASE"
        export LOCALVERSION=-$KREL
        make mrproper
        # The book's menuconfig, as files: defconfig, then Idua's fragments.
        make defconfig
        scripts/kconfig/merge_config.sh -m .config "$FRAGS"/{base,boot,hw,perf,containers}.config
        make olddefconfig
        # Every line of the fragments must have made it into the final
        # config (an option whose dependencies are off is silently dropped).
        python3 - "$FRAGS"/{base,boot,hw,perf,containers}.config << "PYEOF"
import re, sys
cfg = {}
for line in open(".config"):
    m = re.match(r"(CONFIG_\w+)=(.*)", line)
    if m:
        cfg[m[1]] = m[2]
    m = re.match(r"# (CONFIG_\w+) is not set", line)
    if m:
        cfg[m[1]] = "n"
bad = []
for frag in sys.argv[1:]:
    for line in open(frag):
        line = line.strip()
        m = re.match(r"(CONFIG_\w+)=(.*)", line)
        if m:
            key, want = m[1], m[2]
        else:
            m = re.match(r"# (CONFIG_\w+) is not set", line)
            if not m:
                continue
            key, want = m[1], "n"
        got = cfg.get(key, "n")
        if got != want:
            bad.append(f"{frag.split('/')[-1]}: {key} wanted {want}, got {got}")
if bad:
    print("These kernel options didn't make it into the config:")
    print("\n".join(bad))
    sys.exit(1)
print("kernel config: every option from the fragments is in")
PYEOF
        make
        PKG=$STAGE/linux
        rm -rf "$PKG"
        mkdir -p "$PKG/usr/lib/modules"
        # Modules into usr/lib/modules/$KVER. depmod runs after install
        # (its index files are generated, owned by no package, like on Arch).
        make INSTALL_MOD_PATH="$PKG/usr" DEPMOD=/doesnt/exist modules_install
        # The links back to this source tree: it's deleted after the build.
        rm -f "$PKG/usr/lib/modules/$KVER"/{build,source}
        # The book copies these to /boot; Idua keeps them with the modules,
        # and boot-idua.sh puts the kernel on the EFI partition.
        install -m644 arch/x86/boot/bzImage "$PKG/usr/lib/modules/$KVER/vmlinuz"
        install -m644 System.map            "$PKG/usr/lib/modules/$KVER/System.map"
        install -m644 .config               "$PKG/usr/lib/modules/$KVER/config"
        [ "$(make -s kernelrelease)" = "$KVER" ] || { echo "kernel version is $(make -s kernelrelease), expected $KVER"; exit 1; }
        # The package's install script: idua-kernel (from idua-base) runs
        # depmod, and on a running Idua puts the kernel on the EFI partition
        # and in Limine's menu. So pwpm -Us updates the kernel completely.
        # In this chroot it only runs depmod; boot-idua.sh does the rest.
        echo "idua-kernel install $KVER" > "$STAGE/linux.script"
        export PKG PKGREL=$KREL PKGSYSTEM=true PKGSCRIPT=$STAGE/linux.script
        export PKGLICENSE=GPL-2.0-only PKGDEPENDS='"idua-base", "kmod"'
        # pack() from ch8.sh: pkg.def, pwpm -b, pwpm -i
        # shellcheck disable=SC1090
        source <(sed -n '/^slim() {/,/^}/p;/^pack() {/,/^}/p' /sources/ch8.sh)
        pack linux "$KVER_BASE"

        # linux-headers: what building modules outside the kernel needs
        # (nvidia's), laid out as Arch does: /usr/lib/modules/$KVER/build.
        # Same version and release as linux: modules built against one
        # release's headers are for that release's kernel.
        src=/sources/linux-$KVER_BASE
        cd "$src"
        PKG=$STAGE/linux-headers
        rm -rf "$PKG"
        b=$PKG/usr/lib/modules/$KVER/build
        mkdir -p "$b/arch/x86"
        install -m644 -t "$b" .config Makefile Module.symvers System.map
        install -Dm644 kernel/Makefile "$b/kernel/Makefile"
        install -Dm644 arch/x86/Makefile "$b/arch/x86/Makefile"
        cp -a scripts include "$b/"
        cp -a arch/x86/include "$b/arch/x86/"
        install -Dm644 arch/x86/kernel/asm-offsets.s "$b/arch/x86/kernel/asm-offsets.s"
        if [ -x tools/objtool/objtool ]; then install -Dm755 tools/objtool/objtool "$b/tools/objtool/objtool"; fi
        if [ -x tools/bpf/resolve_btfids/resolve_btfids ]; then
            install -Dm755 tools/bpf/resolve_btfids/resolve_btfids "$b/tools/bpf/resolve_btfids/resolve_btfids"
        fi
        find . -name 'Kconfig*' -exec install -Dm644 {} "$b/{}" \;
        find "$b" -type f -name '*.o' -delete
        find -L "$b" -type l -delete          # links into the parts left out
        unset PKGSCRIPT
        export PKG PKGREL=$KREL PKGSYSTEM=true PKGLICENSE=GPL-2.0-only PKGDEPENDS='"linux"'
        pack linux-headers "$KVER_BASE"
        cd /sources
        rm -rf "linux-$KVER_BASE"
    ) > "$log" 2>&1; then
        echo "✗ the kernel build failed. Last lines of $log:"
        tail -n 25 "$log"
        exit 1
    fi
    secs=$(awk -v a="$start" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }')
    sbu=$(awk -v s="$secs" -v u="$SBU" 'BEGIN { printf "%.1f", s / u }')
    printf '✓ 10.3  linux-%s        %6ss  %4s SBU  (book ~2.5)\n' "$KVER_BASE" "$secs" "$sbu"
    grep '^kernel config' "$log"
fi

ls -l "/usr/lib/modules/$KVER/vmlinuz"
echo
echo "Chapter 10 inside the chroot is done. Now leave it and, on Arch:"
echo "  sudo ~/idua/scripts/boot-idua.sh"
