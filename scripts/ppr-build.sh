#!/bin/bash
# Build recipes into packages for ppr, each in a clean system, in dependency
# order. Runs as root on any Linux: your Arch, or GitHub Actions (ci.yml).
#
#   sudo scripts/ppr-build.sh                 every recipe ppr doesn't have at its version yet
#   sudo scripts/ppr-build.sh neovim cmake    just these (built even if ppr has them)
#   options:
#     --light         skip recipes marked heavy (GitHub's runners: 4 cores, 6 hours)
#     --heavy         only those (your PC)
#     --budget MIN    start no build after MIN minutes (the rest waits for the next run)
#     --out DIR       where the packages go (default /var/tmp/ppr-build/out)
#     --work DIR      the build systems, sources and logs (default /var/tmp/ppr-build)
#     --keep          keep the system of a failed build, to look inside
#     --jobs N        build up to N recipes at once, each when what it needs is
#                     built (default 1; on a 16-core PC 4 is good: configure
#                     scripts and links use one core, so one build at a time
#                     leaves most of them idle)
#   then publish what's in --out: scripts/publish.sh <out>/*.pkg.tar.zst
#
# How a recipe is built:
#   1. a base system: base-devel from ppr (the LFS toolchain and idua-base),
#      installed once into <work>/base and updated on each run
#   2. a fresh copy of it for the recipe (an overlay: instant, and the base
#      stays clean), with the recipe's dependencies, runtime and build, from
#      ppr or from this run's own packages
#   3. its sources downloaded and checked (fetch-sources.sh, cached), then
#      install-recipe.sh inside the copy (chroot), without network unless the
#      recipe says [options] network = true (cargo or go fetching locked
#      dependencies)
#   4. the package, if it built; and a check that the build put nothing on
#      the system outside its package (a "make install" that ignored DESTDIR)
# A recipe whose dependency failed is skipped. Logs: <work>/logs/<name>.log.
# Cargo's downloads are shared by every build (<work>/cargo, as CARGO_HOME):
# the COSMIC crates, fetched once.
set -euo pipefail
# Install scripts run in chroots with this PATH (pwpm before 0.2.4 passes its
# own on): /usr/sbin, where ldconfig is, isn't in Arch's sudo PATH
export PATH=$PATH:/usr/local/sbin:/usr/sbin   # added at the end: your own tools (rustup's cargo) stay first

here=$(dirname "$(readlink -f "$0")")
# shellcheck source=scripts/idua-lib.sh
. "$here/idua-lib.sh"
RECIPES=${RECIPES:-$here/../recipes}

mode=all budget=0 keep=no work=/var/tmp/ppr-build out="" only=() jobs=1
while [ $# -gt 0 ]; do
    case $1 in
        --light) mode=light ;;
        --heavy) mode=heavy ;;
        --budget) budget=${2:?}; shift ;;
        --out) out=${2:?}; shift ;;
        --work) work=${2:?}; shift ;;
        --keep) keep=yes ;;
        --jobs) jobs=${2:?}; shift; [[ $jobs =~ ^[1-9][0-9]*$ ]] || { echo "ppr-build: --jobs takes a number"; exit 2; } ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        -*) echo "ppr-build: there's no option $1"; exit 2 ;;
        *) only+=("$1") ;;
    esac
    shift
done
out=${out:-$work/out}
[ "$(id -u)" -eq 0 ] || { echo "Run me as root (sudo): builds run in chroots."; exit 1; }
for c in curl openssl zstd tar unshare chroot mount; do
    command -v "$c" >/dev/null || { echo "$c is missing"; exit 1; }
done
mkdir -p "$work"/{base,sources,logs,runs,cargo,results} "$out"
start=$(date +%s)
log() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }

# ---------- recipes ----------
# key <toml> <key>: a value from [package]/[options] (one line each)
# (a trailing "# comment" isn't part of the value: "network = true  # cargo")
key() { awk -F= -v k="$2" '$1 ~ "^"k" *$" { sub(/^[^=]*= */, ""); sub(/[ \t]+#.*$/, ""); gsub(/^"|" *$/, ""); print; exit }' "$1"; }
deps() { # deps <toml> runtime|build: names, one per line
    awk -F= -v k="$2" '/^\[depends\]/ { d = 1; next } /^\[/ { d = 0 }
        d && $1 ~ "^"k" *$" { sub(/^[^=]*= *\[/, ""); sub(/\].*$/, ""); gsub(/[", ]+/, " "); print }' "$1" | tr ' ' '\n' | grep . || true
}
declare -A ver=() rel=() heavy=() net=()
for t in "$RECIPES"/*/recipe.toml; do
    n=$(key "$t" name)
    ver[$n]=$(key "$t" version)
    rel[$n]=$(key "$t" release)
    heavy[$n]=$(key "$t" heavy)
    net[$n]=$(key "$t" network)
done
toml() { echo "$RECIPES/$1/recipe.toml"; }

# ---------- what ppr has ----------
idx=$work/index
mkdir -p "$idx"
idua_index "$idx"
declare -A have=()
while read -r n v r; do have[$n]="$v-$r"; done < <(awk -F'"' '
    /^\[\[package\]\]/ { if (n != "") print n, v, r; n = v = r = "" }
    /^name = / { n = $2 } /^version = / { v = $2 } /^release = / { r = $0; sub(/^release = /, "", r) }
    END { if (n != "") print n, v, r }' "$idx/body")

# ---------- what to build ----------
todo=()
if [ ${#only[@]} -gt 0 ]; then
    # the recipes named, and what they need that ppr doesn't have at the
    # recipe's version (heavy or not: they were asked for)
    declare -A picked=()
    queue=("${only[@]}")
    while [ ${#queue[@]} -gt 0 ]; do
        n=${queue[0]}; queue=("${queue[@]:1}")
        [ -n "${picked[$n]:-}" ] && continue
        [ -n "${ver[$n]:-}" ] || { echo "no recipe called $n"; exit 1; }
        picked[$n]=1
        [ "${have[$n]:-}" = "${ver[$n]}-${rel[$n]}" ] && continue   # ppr has it already
        todo+=("$n")
        for d in $(deps "$(toml "$n")" runtime; deps "$(toml "$n")" build); do
            [ -n "${ver[$d]:-}" ] && [ "${have[$d]:-}" != "${ver[$d]}-${rel[$d]}" ] && queue+=("$d")
        done
    done
else
    for n in "${!ver[@]}"; do
        [ "${have[$n]:-}" = "${ver[$n]}-${rel[$n]}" ] && continue
        case $mode in
            light) [ "${heavy[$n]}" = true ] && continue ;;
            heavy) [ "${heavy[$n]}" = true ] || continue ;;
        esac
        todo+=("$n")
    done
fi
# Dependencies first (a depth-first walk over the recipes being built)
declare -A in_todo=() state=()
for n in "${todo[@]}"; do in_todo[$n]=1; done
order=()
visit() {
    local n=$1 d
    case ${state[$n]:-} in done) return 0 ;; walking) echo "dependency loop through $n" >&2; exit 1 ;; esac
    state[$n]=walking
    for d in $(deps "$(toml "$n")" runtime; deps "$(toml "$n")" build); do
        [ -n "${in_todo[$d]:-}" ] && visit "$d"
    done
    state[$n]="done"
    order+=("$n")
}
for n in $(printf '%s\n' "${todo[@]}" | sort); do visit "$n"; done
if [ ${#order[@]} -eq 0 ]; then
    case $mode in
        heavy) log "nothing to build: no recipe marked heavy needs a new build" ;;
        light) log "nothing to build: every recipe not marked heavy is in ppr at its version" ;;
        *)     log "nothing to build: ppr has every recipe at its version" ;;
    esac
    echo 0 > "$out/remaining"
    exit 0
fi
log "${#order[@]} to build: ${order[*]}"

# ---------- pwpm and the base system ----------
if [ -n "${PWPM:-}" ]; then
    pwpm=$PWPM
else
    pwpm=$(idua_get_pwpm "$idx")
fi
base=$work/base
# A build root's mounts go away even if the build left something running in
# it (a daemon a test started, a stuck compiler): kill what is chrooted
# there, then unmount, lazily if it's still busy.
release() {
    local r p
    r=$(readlink -f "$1")
    for p in /proc/[0-9]*; do
        [ "$(readlink "$p/root" 2>/dev/null)" = "$r" ] && kill -9 "${p#/proc/}" 2>/dev/null
    done
    idua_umount_api "$r"
    if mountpoint -q "$r/sources/src"; then umount "$r/sources/src" 2>/dev/null || umount -l "$r/sources/src"; fi
    if mountpoint -q "$r/sources/cargo"; then umount "$r/sources/cargo" 2>/dev/null || umount -l "$r/sources/cargo"; fi
    if mountpoint -q "$r"; then umount "$r" 2>/dev/null || { sleep 1; umount "$r" 2>/dev/null; } || umount -l "$r"; fi
    return 0
}
kill_tree() { local c; for c in $(pgrep -P "$1"); do kill_tree "$c"; done; kill "$1" 2>/dev/null; return 0; }
cleanup() {
    local m
    trap '' INT TERM   # a second Ctrl+C mustn't leave mounts behind
    # builds running in the background (and the pwpm or compiler they run)
    # stop too: they don't get Ctrl+C themselves
    for m in $(jobs -p); do kill_tree "$m"; done
    for m in "$work"/runs/*/root; do
        [ -d "$m" ] && release "$m"
    done
    idua_umount_api "$base"
}
trap cleanup EXIT
trap 'echo; log "stopped (Ctrl+C): cleaning up"; exit 130' INT TERM
# An earlier run that was killed may have left its mounts: release them first
for m in "$work"/runs/*/root; do
    [ -d "$m" ] && release "$m"
done
if [ ! -d "$base/var/lib/pwpm/local/base-devel" ]; then
    log "base system: base-devel from ppr into $base"
    idua_layout "$base"
    idua_mount_api "$base"
    "$pwpm" -i base-devel --root "$base" --progress classic > "$work/logs/base.log" 2>&1 ||
        { tail -20 "$work/logs/base.log"; exit 1; }
else
    log "base system: updating"
    idua_mount_api "$base"
    "$pwpm" -Uas --root "$base" --progress classic > "$work/logs/base.log" 2>&1 ||
        { tail -20 "$work/logs/base.log"; exit 1; }
fi
# Build tools many recipes use without naming them (BLFS counts them as
# part of a build system): in every build root. base-devel 1-3 has them too.
"$pwpm" -i cmake nasm --root "$base" --progress classic >> "$work/logs/base.log" 2>&1 ||
    { tail -20 "$work/logs/base.log"; exit 1; }
cp -L /etc/resolv.conf "$base/etc/resolv.conf"
idua_umount_api "$base"

# ---------- sources ----------
log "sources: downloading (several at once; progress in $work/logs/sources.log)"
RECIPES=$RECIPES SOURCES=$work/sources "$here/fetch-sources.sh" "${order[@]}" > "$work/logs/sources.log" 2>&1 ||
    { grep '✗' "$work/logs/sources.log"; log "some sources failed: their recipes will fail"; }

# ---------- build ----------
# (=(): with set -u, an array declared empty is "unbound" when counted)
declare -A built=() failed=()
# The dependencies to install for <name>: names from ppr, and files built in
# this run (with their own runtime dependencies, recursively)
needs() {
    local n=$1 d
    declare -A seen=()
    local queue=() remote=() local_=()
    mapfile -t queue < <(deps "$(toml "$n")" runtime; deps "$(toml "$n")" build)
    while [ ${#queue[@]} -gt 0 ]; do
        d=${queue[0]}; queue=("${queue[@]:1}")
        [ -n "${seen[$d]:-}" ] && continue
        seen[$d]=1
        if [ -n "${built[$d]:-}" ]; then
            local_+=("${built[$d]}")
            mapfile -t -O "${#queue[@]}" queue < <(deps "$(toml "$d")" runtime)
        else
            remote+=("$d")
        fi
    done
    echo "${remote[*]:-}"
    echo "${local_[*]:-}"
}

# One recipe, in the background: its system, its build, its package. Leaves
# the package's path in <work>/results/<name> if it built.
build_one() {
    local n=$1 remote=$2 local_files=$3 run r logf pkg ok cores deps_ok
    run=$work/runs/$n
    [ -d "$run/root" ] && release "$run/root"
    rm -rf --one-file-system "$run"
    mkdir -p "$run"/{upper,ovl,root}
    mount -t overlay overlay -o "lowerdir=$base,upperdir=$run/upper,workdir=$run/ovl" "$run/root"
    r=$run/root
    idua_mount_api "$r"
    mkdir -p "$r/sources/src" "$r/sources/packages" "$r/sources/idua-recipes" "$r/sources/cargo"
    mount --bind "$work/sources" "$r/sources/src"
    mount --bind "$work/cargo" "$r/sources/cargo"
    cp -r "$RECIPES/$n" "$r/sources/idua-recipes/"
    install -m755 "$here/install-recipe.sh" "$here/ch8.sh" "$r/sources/"
    logf=$work/logs/$n.log
    cores=$(nproc)
    {
        # shellcheck disable=SC2086
        deps_ok=yes
        [ -z "$remote" ] || "$pwpm" -i $remote --root "$r" --progress classic || deps_ok=no
        # shellcheck disable=SC2086
        [ $deps_ok = no ] || [ -z "$local_files" ] ||
            "$pwpm" -i $local_files --root "$r" --progress classic || deps_ok=no
        # -l: with several builds at once, make starts no new job while the
        # machine is already busy
        cmd=(chroot "$r" /usr/bin/env -i HOME=/root TERM=dumb PATH=/usr/bin:/usr/sbin
             MAKEFLAGS="-j$cores -l$cores" SOURCES=/sources/src PKGS=/sources/packages
             RECIPES=/sources/idua-recipes CH8=/sources/ch8.sh CARGO_HOME=/sources/cargo
             /bin/bash /sources/install-recipe.sh "$n")
        # (building without them only fails later, with a less clear error)
        if [ $deps_ok = no ]; then echo "✗ $n: its dependencies didn't install (see above)"; false
        elif [ "${net[$n]}" = true ]; then "${cmd[@]}"; else unshare -n "${cmd[@]}"; fi
    } > "$logf" 2>&1 && ok=yes || ok=no
    pkg=$r/sources/packages/$n-${ver[$n]}-${rel[$n]}-x86_64.pkg.tar.zst
    if [ $ok = yes ] && [ -f "$pkg" ]; then
        cp "$pkg" "$out/"
        # Anything the build left on the system that no package owns?
        # (an /etc file a package installs comes from its usr/share/factory/etc)
        awk -F'\t' '{ print $1; if (sub(/^usr\/share\/factory\/etc\//, "etc/", $1)) print $1 }' \
            "$r"/var/lib/pwpm/local/*/files.tsv | sort -u > "$run/owned"
        (cd "$run/upper" && find usr etc opt -xdev -type f 2>/dev/null) | sort |
            grep -vxF -f "$run/owned" |
            grep -vE '^(etc/ld\.so\.cache|usr/share/info/dir|etc/resolv\.conf|usr/lib/locale/|usr/share/mime/|etc/pwpm/|etc/ssl/|etc/pki/|.*/__pycache__/|usr/lib/modules/[^/]+/modules\.|usr/share/fonts/.*/fonts\.(dir|scale)$)' \
            > "$run/leaked" || true
        if [ -s "$run/leaked" ]; then
            log "  ⚠ $n put $(wc -l < "$run/leaked") file(s) outside its package (DESTDIR ignored?), e.g.:"
            head -5 "$run/leaked" | sed 's/^/      \//'
            cp "$run/leaked" "$work/logs/$n.leaked"
        fi
        log "✓ $n ($(du -h "$pkg" | cut -f1))"
        echo "$out/${pkg##*/}" > "$work/results/$n"
    else
        log "✗ $n: build failed; the end of its log:"
        tail -15 "$logf" | sed 's/^/      /'
    fi
    release "$r"
    if [ $ok = yes ] || [ $keep = no ]; then rm -rf --one-file-system "$run"; fi
    return 0
}

# Up to --jobs builds at once; a recipe starts when everything it needs
# from this run is built, and is skipped when something it needs failed.
rm -f "$work/results"/*
declare -A st=() pid_of=()
# A package an earlier run built into --out at the recipe's version (and
# not published yet) is used, not built again: a run stopped halfway
# continues where it was.
for n in "${order[@]}"; do
    f=$out/$n-${ver[$n]}-${rel[$n]}-x86_64.pkg.tar.zst
    if [ -f "$f" ]; then built[$n]=$f st[$n]=done; log "✓ $n (built before: $f)"; fi
done
# Everything <name> needs on its build system: its dependencies, and theirs at
# run time. A build waits for all of these that this run builds, not only the
# direct ones (xdg-utils needs xmlto, which needs docbook).
closure() {
    local n=$1 d
    declare -A seen=()
    local queue=()
    mapfile -t queue < <(deps "$(toml "$n")" runtime; deps "$(toml "$n")" build)
    while [ ${#queue[@]} -gt 0 ]; do
        d=${queue[0]}; queue=("${queue[@]:1}")
        [ -n "${seen[$d]:-}" ] && continue
        seen[$d]=1
        [ -n "${ver[$d]:-}" ] && mapfile -t -O "${#queue[@]}" queue < <(deps "$(toml "$d")" runtime)
    done
    echo "${!seen[@]}"
}
declare -A closure_of=()
for n in "${order[@]}"; do closure_of[$n]=$(closure "$n"); done
running=0 stop=no
while :; do
    launched=no
    for n in "${order[@]}"; do
        [ -z "${st[$n]:-}" ] || continue
        [ $stop = no ] && [ "$running" -lt "$jobs" ] || break
        ready=yes blocked=""
        for d in ${closure_of[$n]}; do
            [ -n "${in_todo[$d]:-}" ] || continue
            if [ -n "${failed[$d]:-}" ]; then blocked=$d; break; fi
            [ -n "${built[$d]:-}" ] || ready=no
        done
        if [ -n "$blocked" ]; then
            failed[$n]="needs $blocked, which failed"; st[$n]=done
            log "✗ $n: skipped (${failed[$n]})"
            launched=yes
            continue
        fi
        [ $ready = yes ] || continue
        if [ "$budget" -gt 0 ] && [ $(( $(date +%s) - start )) -ge $(( budget * 60 )) ]; then
            log "time budget used up: the rest waits for the next run"
            stop=yes
            break
        fi
        # (not "< <(needs ...)": wait -n below would also catch that
        # process substitution ending, which isn't a build)
        nd=$(needs "$n"); remote=${nd%%$'\n'*} local_files=${nd#*$'\n'}
        log "▶ $n ${ver[$n]}-${rel[$n]}"
        build_one "$n" "$remote" "$local_files" &
        pid_of[$!]=$n st[$n]=running
        running=$((running + 1)) launched=yes
    done
    if [ "$running" -eq 0 ]; then
        [ $launched = yes ] && [ $stop = no ] && continue
        break
    fi
    done_pid=""
    wait -n -p done_pid || true
    [ -n "$done_pid" ] && [ -n "${pid_of[$done_pid]:-}" ] || continue   # not one of the builds
    n=${pid_of[$done_pid]}
    unset "pid_of[$done_pid]"
    running=$((running - 1)) st[$n]=done
    if [ -s "$work/results/$n" ]; then
        built[$n]=$(cat "$work/results/$n")
    else
        failed[$n]="build failed: $work/logs/$n.log"
    fi
done

# ---------- summary ----------
remaining=0
for n in "${order[@]}"; do
    [ -n "${built[$n]:-}" ] || [ -n "${failed[$n]:-}" ] || remaining=$((remaining + 1))
done
echo "$remaining" > "$out/remaining"
echo
log "built ${#built[@]}, failed ${#failed[@]}, left for the next run $remaining"
for n in "${!failed[@]}"; do echo "  ✗ $n: ${failed[$n]}"; done
[ ${#failed[@]} -eq 0 ]
