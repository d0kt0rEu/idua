#!/bin/bash
# Give chapter 8's packages the install scripts they were built without, so
# they can go into ppr and install a new system (idua-install.sh).
#
#   /sources/repack-scripts.sh           show each package's script; changes nothing
#   /sources/repack-scripts.sh --apply   repack those packages (release + 1) and reinstall
#   ... --redo NAME                      also redo NAME's script, though it has one
#                                        (one this script made before a fix)
#
# Run inside the chroot. Chapter 8 packed its packages before pack() wrote
# .pwpm/install.sh: back then pack did these steps by hand after installing,
# on this system only. This script works them out again from this system,
# where they were done:
#   - file owners: files a package installed that aren't root:root here
#     (dbus's launch helper, util-linux's wall), with their mode
#   - ldconfig for packages with libraries, install-info for their manuals
#   - /etc links and empty /etc folders no package owns: each goes to the
#     package whose chapter 8 log shows it being made (pack ran ln -sv and
#     install -v -d). Ones no log explains are listed for a decision.
#     Not these: unit links under /etc/systemd (which services are enabled:
#     systemctl preset-all sets them on a new system, and a package upgrade
#     must never turn a service back on), and what idua-install writes
#     (localtime, resolv.conf, mtab) or idua-base links (os-release).
# The payload of each package stays byte for byte the same; only .pwpm/
# changes (the script, and pkg.def's release and [meta] script).
set -euo pipefail

ROOT=${ROOT:-}                       # for testing: a system in another folder
LOGS=${LOGS:-$ROOT/sources/ch8-logs}
PKGS=${PKGS:-$ROOT/sources/packages}
STAGE=${STAGE:-$ROOT/sources/pkg}
DB=$ROOT/var/lib/pwpm/local
PWPM=(pwpm)
[ -z "$ROOT" ] || PWPM=(pwpm --root "$ROOT")
apply=no redo=()
while [ $# -gt 0 ]; do
    case $1 in
        --apply) apply=yes ;;
        --redo)  redo+=("${2:?--redo needs a package name}"); shift ;;
        *) echo "usage: repack-scripts.sh [--apply] [--redo NAME]..."; exit 1 ;;
    esac
    shift
done

if [ -z "$ROOT" ]; then
    [ "$(id -u)" -eq 0 ] || { echo "Run me as root inside the chroot."; exit 1; }
    [ -d /sources/ch8-logs ] || { echo "No /sources/ch8-logs: run me inside the chroot."; exit 1; }
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Installed packages without an install script whose archive is in $PKGS
: > "$work/todo"
while read -r name vr; do
    if [ -f "$DB/$name/install.sh" ] && ! printf '%s\n' "${redo[@]}" | grep -qxF "$name"; then
        continue
    fi
    [ -f "$PKGS/$name-$vr-x86_64.pkg.tar.zst" ] || continue
    printf '%s\t%s\n' "$name" "$vr" >> "$work/todo"
done < <("${PWPM[@]}" -l)

# Which package installed each path (files and folders)
while IFS=$'\t' read -r name _; do
    awk -F'\t' -v n="$name" '{ print $1 "\t" $2 "\t" n }' "$DB/$name/files.tsv"
done < "$work/todo" > "$work/paths"

# 1. Owners: installed files and folders that aren't root:root here
find "$ROOT/usr" -xdev ! -type l \( ! -uid 0 -o ! -gid 0 \) -printf '%U:%G\t%m\t%P\n' |
    awk -F'\t' 'NR == FNR { owner[$1] = $3; next }
                ("usr/" $3) in owner { print owner["usr/" $3] "\t" $1 "\t" $2 "\t/usr/" $3 }' \
        "$work/paths" - > "$work/owners"

# 2. /etc entries no package owns, and the chapter 8 log that made each.
#    A log belongs to the package it packed ("packed <name>-<version>-").
: > "$work/logmap"
for log in "$LOGS"/*.log; do
    case ${log##*/} in repack-*) continue ;; esac
    while IFS=$'\t' read -r name vr; do
        if grep -qF "packed $name-${vr%-*}-" "$log"; then
            printf '%s\t%s\n' "$log" "$name" >> "$work/logmap"
        fi
    done < "$work/todo"
done
: > "$work/etc"
: > "$work/unknown"
while IFS= read -r e; do
    rel=${e#"$ROOT"}
    case $rel in
        /etc/systemd/system/*|/etc/systemd/user/*|/etc/localtime|/etc/resolv.conf|/etc/mtab|/etc/os-release) continue ;;
        # made on the installed system, not by a package: make-ca -g writes the
        # certificate links, the installer's layout makes /etc/opt and
        # /etc/sysconfig, iwd keeps its (optional) settings in /etc/iwd
        /etc/ssl/certs/*.[0-9]|/etc/ssl/local|/etc/opt|/etc/sysconfig|/etc/iwd) continue ;;
    esac
    # owned by a package (a link pwpm installed)? then it isn't ours to make
    "${PWPM[@]}" -o "$rel" >/dev/null 2>&1 && continue
    case $rel in
        # systemd's (meson's) install log doesn't quote the paths it makes
        /etc/binfmt.d|/etc/credstore|/etc/credstore.encrypted|/etc/kernel/install.d|\
        /etc/modules-load.d|/etc/sysctl.d|/etc/tmpfiles.d|/etc/user-tmpfiles.d|\
        /etc/systemd/network|/etc/systemd/user|/etc/xdg/systemd/user|\
        /etc/udev/hwdb.d|/etc/udev/rules.d|\
        /etc/profile.d/*systemd*|/etc/ssh/ssh_config.d/*systemd*|/etc/ssh/sshd_config.d/*systemd*)
            makers=systemd ;;
        *)
            makers=$(awk -F'\t' '{ print $1 }' "$work/logmap" | xargs -r grep -lF "'$rel'" 2>/dev/null |
                     while read -r l; do awk -F'\t' -v l="$l" '$1 == l { print $2 }' "$work/logmap"; done | sort -u || true) ;;
    esac
    if [ "$(echo "$makers" | grep -c .)" -eq 1 ]; then
        if [ -L "$e" ]; then
            printf '%s\tlink\t%s\t%s\n' "$makers" "$rel" "$(readlink "$e")"
        else
            printf '%s\tdir\t%s\t%s\n' "$makers" "$rel" "$(stat -c %a "$e")"
        fi >> "$work/etc"
    else
        printf '%s  (%s)\n' "$rel" "$(echo "${makers:-no log}" | tr '\n' ' ' | sed 's/ $//')" >> "$work/unknown"
    fi
done < <(find "$ROOT/etc" -xdev \( -type l -o -type d -empty \) | sort)

# 3. Each package's script
changed=0
while IFS=$'\t' read -r name vr; do
    script=$work/$name.sh
    {
        awk -F'\t' -v n="$name" '$1 == n && $2 == "dir" { printf "[ -d %s ] || install -d -m %s %s\n", $3, $4, $3 }' "$work/etc"
        awk -F'\t' -v n="$name" '$1 == n && $2 == "link" {
            d = $3; sub(/\/[^\/]*$/, "", d)
            printf "mkdir -p %s\n[ -e %s ] || [ -L %s ] || ln -s %s %s\n", d, $3, $3, $4, $3 }' "$work/etc"
        awk -F'\t' -v n="$name" '$1 == n { printf "chown %s %s\nchmod %s %s\n", $2, $4, $3, $4 }' "$work/owners"
        if awk -F'\t' '$2 == "f" && $1 ~ /^usr\/lib\/[^\/]*\.so/' "$DB/$name/files.tsv" | grep -q .; then
            echo "ldconfig"
        fi
        awk -F'\t' '$2 == "f" && $1 ~ /^usr\/share\/info\/[^\/]*\.info$/ {
            printf "install-info /%s /usr/share/info/dir || true\n", $1 }' "$DB/$name/files.tsv"
    } > "$script"
    [ -s "$script" ] || continue
    changed=$((changed + 1))
    rel=${vr##*-} ver=${vr%-*}
    echo "=== $name $ver-$rel → $ver-$((rel + 1))"
    sed 's/^/    /' "$script"
    [ $apply = yes ] || continue

    dir=$STAGE/scripts-$name
    rm -rf "$dir"
    mkdir -p "$dir"
    tar --zstd -xpf "$PKGS/$name-$vr-x86_64.pkg.tar.zst" -C "$dir"
    {
        echo "# $name: what finishes installing it (pwpm runs this after every"
        echo "# install and upgrade, inside the system it installs into)."
        echo "set -e"
        cat "$script"
    } > "$dir/.pwpm/install.sh"
    sed -i -e "s/^release = $rel\$/release = $((rel + 1))/" \
           -e '/^script = /d' -e '/^files = "files.tsv"$/a script = "install.sh"' "$dir/.pwpm/pkg.def"
    (cd "$PKGS" && "${PWPM[@]:0:1}" -b "$dir/.pwpm/pkg.def" --progress classic)
    "${PWPM[@]}" -i "$PKGS/$name-$ver-$((rel + 1))-x86_64.pkg.tar.zst" --progress classic
    rm -rf "$dir"
done < "$work/todo"

echo
if [ -s "$work/unknown" ]; then
    echo "/etc entries no package owns and no single log explains (decide by hand):"
    sed 's/^/    /' "$work/unknown"
fi
if [ $apply = yes ]; then
    echo "$changed package(s) repacked with their scripts. Publish them with publish.sh on Arch."
else
    echo "$changed package(s) would get a script. Nothing changed: --apply does it."
fi
