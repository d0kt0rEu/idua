#!/bin/bash
# Build a recipe and install it with pwpm.
#   /sources/install-recipe.sh curl                (in the chroot, or on Idua)
#   RECIPES=~/idua/recipes install-recipe.sh curl  (from a checkout elsewhere)
#
# A recipe (~/idua/recipes/<name>, see its README) is recipe.toml plus
# build.sh. Until pwpm builds recipes itself, this script does its job:
#   1. checks the recipe's sources in $SOURCES (fetch-sources.sh downloads
#      them on Arch) against their sha256, or md5 where only that is known
#   2. runs build() and package() from build.sh, each in the same empty work
#      folder, with $srcdir (the recipe folder), $pkgdir (the package
#      folder package() fills), $SOURCES, $pkgname and $pkgver
#   3. packs and installs $pkgdir with pack() from ch8.sh, the same path every
#      chapter 8 package took: merged /usr, stripping, /etc files as configs,
#      setuid declared, owners kept
#   post_install() from build.sh, if there is one (users, generated files:
#   what pacman's .install files do), goes into the package's install script,
#   which pwpm runs after installing it, here and on any Idua that installs it
#   from the repo. So it must be safe to run again, and can't use $SOURCES.
set -euo pipefail

name=${1:?usage: install-recipe.sh <recipe name>}
RECIPES=${RECIPES:-/sources/idua-recipes}
CH8=${CH8:-/sources/ch8.sh}
export SOURCES=${SOURCES:-/sources}
export PKGS=${PKGS:-/sources/packages}
src=$RECIPES/$name
toml=$src/recipe.toml
[ -f "$toml" ] && [ -f "$src/build.sh" ] ||
    { echo "No recipe at $src (it needs recipe.toml and build.sh)."; exit 1; }

# The [package] keys, [depends] runtime and [options] strip, read line by line
# (recipes keep each on one line).
key() { awk -v k="$1" -F= '$1 ~ "^"k" *$" { sub(/^[^=]*= */, ""); gsub(/^"|" *(#.*)?$/, ""); print; exit }' "$toml"; }
pkg=$(key name) ver=$(key version) rel=$(key release) license=$(key license)
# system = true: part of the system itself (updated with pwpm -Us)
system=$(key system); system=${system:-false}
case $system in true|false) ;; *) echo "recipe.toml: system must be true or false"; exit 1 ;; esac
deplist() { awk -F= -v k="$1" '/^\[depends\]/ { d = 1; next } /^\[/ { d = 0 } d && $1 ~ "^"k" *$" { sub(/^[^=]*= *\[/, ""); sub(/\].*$/, ""); print }' "$toml"; }
depends=$(deplist runtime)
# build = [...]: needed only to build it (cmake), so not in the package's pkg.def
builddeps=$(deplist build)
strip=$(awk -F= '/^\[options\]/ { o = 1; next } /^\[/ { o = 0 } o && $1 ~ /^strip *$/ { gsub(/[ "]/, "", $2); print $2 }' "$toml")

# Dependencies that aren't installed yet: build them first.
missing=""
for d in $(echo "$depends $builddeps" | tr -d '",'); do
    pwpm -l | grep "^$d " >/dev/null || missing="$missing $d"
done
[ -z "$missing" ] || { echo "$pkg needs:$missing (install those recipes first)"; exit 1; }

# 1. Sources: one [[source]] table per file, with url and sha256 and/or md5.
awk '/^\[\[source\]\]/ { if (u != "") print u "|" s "|" m "|" f; u = s = m = f = ""; t = 1; next }
     /^\[/ { if (u != "") print u "|" s "|" m "|" f; u = s = m = f = ""; t = 0; next }
     t && /^file *=/ { f = $0; sub(/^[^"]*"/, "", f); sub(/".*$/, "", f) }
     t && /^url *=/ { u = $0; sub(/^[^"]*"/, "", u); sub(/".*$/, "", u) }
     t && /^sha256 *=/ { s = $0; sub(/^[^"]*"/, "", s); sub(/".*$/, "", s) }
     t && /^md5 *=/ { m = $0; sub(/^[^"]*"/, "", m); sub(/".*$/, "", m) }
     END { if (u != "") print u "|" s "|" m "|" f }' "$toml" |
while IFS='|' read -r url sha md5 fname; do
    fname=${fname:-${url##*/}}
    file=$SOURCES/$fname
    [ -f "$file" ] || { echo "Missing source $file: run fetch-sources.sh $name on Arch."; exit 1; }
    if [ -n "$sha" ]; then
        echo "$sha  $file" | sha256sum -c --quiet || exit 1
    elif [ -n "$md5" ]; then
        echo "$md5  $file" | md5sum -c --quiet || exit 1
        echo "note: $fname matches its md5; record its sha256 in recipe.toml: $(sha256sum "$file" | cut -d' ' -f1)"
    else
        echo "note: $fname has no checksum in recipe.toml (fetched over HTTPS)"
    fi
done

stage=$(mktemp -d "${TMPDIR:-/tmp}/recipe-$name.XXXXXX")
trap 'rm -rf "$stage"' EXIT
export srcdir=$src pkgdir=$stage/pkg pkgname=$pkg pkgver=$ver
mkdir "$pkgdir" "$stage/work"

# 2. build() and package(), each starting in the work folder
for step in build package; do
    (
        set -e
        cd "$stage/work"
        # shellcheck disable=SC1091
        source "$srcdir/build.sh"
        if declare -F $step >/dev/null; then $step; fi
    )
done

# post_install(), written out for the package's install script
(
    # shellcheck disable=SC1091
    source "$srcdir/build.sh"
    if declare -F post_install >/dev/null; then
        declare -f post_install
        echo post_install
    fi
) > "$stage/post_install.sh"

# 3. pack() and slim() from ch8.sh: pkg.def, pwpm -b, pwpm -i
# shellcheck disable=SC1090
source <(sed -n '/^slim() {/,/^}/p;/^pack() {/,/^}/p' "$CH8")
PKG=$pkgdir PKGREL=$rel PKGLICENSE=$license PKGDEPENDS=$depends PKGSYSTEM=$system \
    PKGSCRIPT=$([ -s "$stage/post_install.sh" ] && echo "$stage/post_install.sh") \
    NOSTRIP=$([ "$strip" = false ] && echo 1) pack "$pkg" "$ver"
