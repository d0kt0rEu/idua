#!/bin/bash
# Publish packages to ppr, Idua's online package repo (github.com/d0kt0rEu/ppr).
# Runs on Arch, as you (not root): gh uses your GitHub login.
#
#   ~/idua/scripts/publish.sh --setup          once: signing key, ppr checkout, release
#   ~/idua/scripts/publish.sh curl git         publish the newest build of these
#   ~/idua/scripts/publish.sh some.pkg.tar.zst or a package file
#   ~/idua/scripts/publish.sh                  just re-sign and push the index
#
# How the repo works (docs/ppr.md has more):
#   - every package file is an asset of ppr's release "x86_64"
#   - ppr's x86_64/index.toml lists them all (version, dependencies, size,
#     sha256), signed with your key; pwpm checks that signature against
#     /usr/share/pwpm/keys/ppr.pub, which idua-base ships
#   - packages go up first, the index last, so the index never names a file
#     that isn't there yet
#
# Needs on Arch: sudo pacman -S --needed github-cli zstd   (and gh auth login)
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
REPO=${REPO:-d0kt0rEu/ppr}
TAG=${TAG:-x86_64}                                    # the release, and the index's folder
PPR=${PPR:-$HOME/ppr}                                 # a checkout of ppr
MIRROR=${MIRROR:-$HOME/.cache/pwpm-publish/$TAG}      # a copy of every published package
KEY=${KEY:-$HOME/.config/pwpm/ppr.key}                # the secret signing key
PKGS=${PKGS:-/mnt/lfs/sources/packages}               # where builds land
PWPM=${PWPM:-$here/../pwpm/target/release/pwpm}
PUBKEY_IN_REPO=$here/../recipes/idua-base/files/usr/share/pwpm/keys/ppr.pub
FILES_URL=https://github.com/$REPO/releases/download/$TAG

need() { command -v "$1" >/dev/null || { echo "$1 is missing: sudo pacman -S --needed $2"; exit 1; }; }
need gh github-cli
need zstd zstd
[ "$(id -u)" -ne 0 ] || { echo "Run me as yourself, not with sudo (gh needs your login)."; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh isn't logged in: gh auth login"; exit 1; }
# The pwpm that signs the index must read the packages' pkg.def, so it's
# always the current source (cargo does nothing when it's up to date).
(cd "$here/../pwpm" && cargo build --release -q)

setup() {
    if [ -f "$KEY" ]; then
        echo "✓ signing key: $KEY"
    else
        mkdir -p "$(dirname "$KEY")"
        chmod 700 "$(dirname "$KEY")"
        "$PWPM" --keygen "$KEY"
    fi
    mkdir -p "$(dirname "$PUBKEY_IN_REPO")"
    cp "${KEY%.key}.pub" "$PUBKEY_IN_REPO"
    chmod 644 "$PUBKEY_IN_REPO"
    echo "✓ public key copied into idua-base: recipes/idua-base/files/usr/share/pwpm/keys/ppr.pub"

    [ -d "$PPR/.git" ] || gh repo clone "$REPO" "$PPR"
    mkdir -p "$PPR/$TAG"
    [ -f "$PPR/README.md" ] || cp "$here/../docs/ppr.md" "$PPR/README.md"
    [ -f "$PPR/LICENSE" ] || cp "$here/../LICENSE" "$PPR/LICENSE"
    if [ -n "$(git -C "$PPR" status --porcelain)" ]; then
        git -C "$PPR" add -A
        git -C "$PPR" commit -qm "README and license (GPL-3.0-or-later)"
        git -C "$PPR" push -q -u origin HEAD
        echo "✓ ppr: README and LICENSE pushed"
    fi
    if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
        echo "✓ release $TAG exists"
    else
        gh release create "$TAG" -R "$REPO" --title "Packages ($TAG)" \
            --notes "Package files for Idua's pwpm. The list of what's here, and its signature, is $TAG/index.toml in the repo. Install with: pwpm -i <name>"
        echo "✓ release $TAG created"
    fi
    echo
    echo "Keep $KEY private, and back it up somewhere safe (off this disk too):"
    echo "whoever has it can sign packages every Idua trusts."
}

if [ "${1:-}" = --setup ]; then
    setup
    exit 0
fi
[ -f "$KEY" ] && [ -d "$PPR/.git" ] || { echo "Run $0 --setup first."; exit 1; }

# 1. What's in the release already, so a new machine (or an empty mirror)
#    still signs an index that lists everything.
mkdir -p "$MIRROR"
mapfile -t assets < <(gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name')
for a in "${assets[@]}"; do
    case $a in *.pkg.tar.zst) ;; *) continue ;; esac
    if [ ! -f "$MIRROR/$a" ]; then
        echo "↓ $a (published earlier, not in the local copy)"
        gh release download "$TAG" -R "$REPO" -p "$a" -D "$MIRROR"
    fi
done

# 2. The packages asked for, recompressed small for downloading
#    (zstd -19; local builds use -3 to pack fast).
newest() { # newest file for a package name in $PKGS
    find "$PKGS" -maxdepth 1 -name "$1-[0-9]*-*-x86_64.pkg.tar.zst" -printf '%f\n' |
        awk -v n="$1" 'substr($0, 1, length(n) + 1) == n "-" &&
                       substr($0, length(n) + 2) ~ /^[0-9][^-]*-[0-9]+-x86_64\.pkg\.tar\.zst$/' |
        sort -V | tail -1
}
new=()
for arg in "$@"; do
    if [ -f "$arg" ]; then
        src=$arg
    else
        f=$(newest "$arg")
        [ -n "$f" ] || { echo "✗ no build of $arg in $PKGS"; exit 1; }
        src=$PKGS/$f
    fi
    name=${src##*/}
    if [ -f "$MIRROR/$name" ]; then
        echo "✓ $name is published already (raise the release to publish a new build)"
        continue
    fi
    echo "=== $name: recompressing for the repo ==="
    zstd -q -d -c "$src" | zstd -q -19 -T0 -o "$MIRROR/$name.part"
    mv "$MIRROR/$name.part" "$MIRROR/$name"
    echo "    $(du -h "$src" | cut -f1) → $(du -h "$MIRROR/$name" | cut -f1)"
    new+=("$MIRROR/$name")
done

# 3. Upload them (the index goes last).
if [ ${#new[@]} -gt 0 ]; then
    echo "=== uploading ${#new[@]} package(s) ==="
    gh release upload "$TAG" -R "$REPO" "${new[@]}"
    mapfile -t assets < <(gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name')
    for f in "${new[@]}"; do
        printf '%s\n' "${assets[@]}" | grep -qxF "${f##*/}" ||
            { echo "✗ ${f##*/} isn't in the release under its own name: GitHub renamed it?"; exit 1; }
    done
fi

# 4. Sign the index and push it.
"$PWPM" --index "$MIRROR" --key "$KEY" --files "$FILES_URL" --progress classic
git -C "$PPR" pull -q --rebase
cp "$MIRROR/index.toml" "$PPR/$TAG/index.toml"
git -C "$PPR" add "$TAG/index.toml"
if git -C "$PPR" diff --cached --quiet; then
    echo "✓ index unchanged"
else
    names=$(for f in "${new[@]}"; do basename "$f" .pkg.tar.zst; done | tr '\n' ' ')
    git -C "$PPR" commit -qm "index: ${names:-re-signed}"
    git -C "$PPR" push -q origin HEAD
    echo "✓ index pushed: pwpm -y on Idua sees it within a few minutes (GitHub caches raw files)"
fi
