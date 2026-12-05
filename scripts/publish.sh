#!/bin/bash
# Publish packages to ppr, Idua's online package repo (github.com/d0kt0rEu/ppr).
# Runs on Arch, as you (not root): gh uses your GitHub login.
#
#   ~/idua/scripts/publish.sh --setup          once: signing key, ppr checkout, release
#   ~/idua/scripts/publish.sh curl git         publish the newest build of these
#   ~/idua/scripts/publish.sh some.pkg.tar.zst or a package file
#   ~/idua/scripts/publish.sh                  just re-sign and push the index
#
# The new index is the current one (ppr's x86_64/index.toml) plus what's new,
# so no copy of the whole repo is needed: GitHub Actions publishes the same
# way (ci.yml), with the key in PPR_SIGNING_KEY and a token in GH_TOKEN.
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
KEY=${KEY:-$HOME/.config/pwpm/ppr.key}                # the secret signing key (or PPR_SIGNING_KEY: its hex)
PKGS=${PKGS:-/mnt/lfs/sources/packages}               # where builds land
PWPM=${PWPM:-$here/../pwpm/target/release/pwpm}
PUBKEY_IN_REPO=$here/../recipes/idua-base/files/usr/share/pwpm/keys/ppr.pub
FILES_URL=https://github.com/$REPO/releases/download/$TAG

need() { command -v "$1" >/dev/null || { echo "$1 is missing: sudo pacman -S --needed $2"; exit 1; }; }
need gh github-cli
need zstd zstd
[ "$(id -u)" -ne 0 ] || { echo "Run me as yourself, not with sudo (gh needs your login)."; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh isn't logged in: gh auth login (or GH_TOKEN)"; exit 1; }
# The pwpm that signs the index must read the packages' pkg.def, so it's
# always the current source (cargo does nothing when it's up to date).
[ -n "${PWPM_PREBUILT:-}" ] || (cd "$here/../pwpm" && cargo build --release -q)
stage=$(mktemp -d "${TMPDIR:-/tmp}/publish.XXXXXX")
trap 'rm -rf "$stage"' EXIT
# In GitHub Actions the key comes as a secret, never as a file in the repo
if [ -n "${PPR_SIGNING_KEY:-}" ]; then
    KEY=$stage/ppr.key
    (umask 077; echo "$PPR_SIGNING_KEY" > "$KEY")
fi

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
[ -f "$KEY" ] || { echo "No signing key ($KEY): run $0 --setup first."; exit 1; }
if [ ! -d "$PPR/.git" ]; then
    gh repo clone "$REPO" "$PPR" -- -q
fi
gh auth setup-git >/dev/null 2>&1 || true
git -C "$PPR" config user.name >/dev/null || git -C "$PPR" config user.name "ppr publisher"
git -C "$PPR" config user.email >/dev/null || git -C "$PPR" config user.email "ppr@users.noreply.github.com"
git -C "$PPR" pull -q --rebase
index=$PPR/$TAG/index.toml

# What's published already: the files the current index names
published() { [ -f "$index" ] && grep -qxF "file = \"$1\"" <(sed -n '/^\[\[package\]\]/,$p' "$index"); }

# 1. The packages asked for, recompressed small for downloading
#    (zstd -19; local builds use -3 to pack fast).
newest() { # newest file for a package name in $PKGS (or in the folder $2)
    find "${2:-$PKGS}" -maxdepth 1 -name "$1-[0-9]*-*-x86_64.pkg.tar.zst" -printf '%f\n' |
        awk -v n="$1" 'substr($0, 1, length(n) + 1) == n "-" &&
                       substr($0, length(n) + 2) ~ /^[0-9][^-]*-[0-9]+-x86_64\.pkg\.tar\.zst$/' |
        sort -V | tail -1
}
new=()
for arg in "$@"; do
    if [ -f "$arg" ]; then
        src=$arg
        # an older build beside a newer one (out/*.pkg.tar.zst after a
        # release was raised): only the newest goes up
        pkg=${src##*/}; pkg=${pkg%-*-*-x86_64.pkg.tar.zst}
        if [ "$(newest "$pkg" "$(dirname "$src")")" != "${src##*/}" ]; then
            echo "· ${src##*/}: a newer build is beside it, skipped"
            continue
        fi
    elif [[ $arg == */* ]]; then
        # a path that isn't there: usually a *.pkg.tar.zst that matched nothing
        echo "✗ $arg: no such file (nothing was built?)"; exit 1
    else
        f=$(newest "$arg")
        [ -n "$f" ] || { echo "✗ no build of $arg in $PKGS"; exit 1; }
        src=$PKGS/$f
    fi
    name=${src##*/}
    # GitHub renames a release file with other characters (a + becomes a .),
    # and then the index would point at a file that isn't there
    if [[ ! $name =~ ^[A-Za-z0-9._-]+$ ]]; then
        echo "✗ $name: GitHub would rename it (only letters, digits, . _ - stay)"; exit 1
    fi
    if published "$name"; then
        echo "✓ $name is published already (raise the release to publish a new build)"
        continue
    fi
    echo "=== $name: recompressing for the repo ==="
    zstd -q -d -c "$src" | zstd -q -19 -T0 -o "$stage/$name"
    echo "    $(du -h "$src" | cut -f1) → $(du -h "$stage/$name" | cut -f1)"
    new+=("$stage/$name")
done

# 2. Upload them (the index goes last). --clobber: a file left by a run
#    that stopped before its index went up.
if [ ${#new[@]} -gt 0 ]; then
    echo "=== uploading ${#new[@]} package(s) ==="
    gh release upload "$TAG" -R "$REPO" --clobber "${new[@]}"
    # Each new file, at the address pwpm downloads it from: GitHub answers
    # with a redirect to the file when it's there. (The release's file list
    # can't be trusted for this: page by page it repeats some files and
    # leaves others out.) A fresh upload may take a moment to be served.
    missing=("${new[@]##*/}")
    for try in $(seq 1 6); do
        still=()
        for f in "${missing[@]}"; do
            code=$(curl -s -o /dev/null -I --connect-timeout 15 -w '%{http_code}' "$FILES_URL/$f")
            [ "$code" = 302 ] || [ "$code" = 200 ] || still+=("$f")
        done
        missing=("${still[@]}")
        [ ${#missing[@]} -eq 0 ] && break
        echo "    ${#missing[@]} of the new files can't be downloaded yet: waiting ($try/6)"
        sleep 10
    done
    if [ ${#missing[@]} -gt 0 ]; then
        printf '✗ not downloadable from the release: %s\n' "${missing[@]}"
        echo "  (run publish again: what's there is uploaded again, then the index)"
        exit 1
    fi
    echo "✓ all ${#new[@]} new files can be downloaded from the release"
fi

# 3. Sign the index (the current one plus the new packages) and push it.
merge=()
[ -f "$index" ] && merge=(--merge "$index")
"$PWPM" --index "$stage" --key "$KEY" --files "$FILES_URL" "${merge[@]}" --progress classic
mkdir -p "$PPR/$TAG"
cp "$stage/index.toml" "$index"
git -C "$PPR" add "$TAG/index.toml"
if git -C "$PPR" diff --cached --quiet; then
    echo "✓ index unchanged"
else
    names=$(for f in "${new[@]}"; do basename "$f" .pkg.tar.zst; done | tr '\n' ' ')
    git -C "$PPR" commit -qm "index: ${names:-re-signed}"
    # Another publisher (GitHub Actions, or you) may have pushed meanwhile:
    # sign again on top of theirs
    if ! git -C "$PPR" push -q origin HEAD 2>/dev/null; then
        git -C "$PPR" reset -q --hard HEAD~1
        git -C "$PPR" pull -q --rebase
        "$PWPM" --index "$stage" --key "$KEY" --files "$FILES_URL" --merge "$index" --progress classic
        cp "$stage/index.toml" "$index"
        git -C "$PPR" add "$TAG/index.toml"
        git -C "$PPR" commit -qm "index: ${names:-re-signed}"
        git -C "$PPR" push -q origin HEAD
    fi
    echo "✓ index pushed: pwpm -y on Idua sees it within a few minutes (GitHub caches raw files)"
fi
