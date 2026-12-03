#!/bin/bash
# Build a recipe, pack it and install it with pwpm.
#   /sources/install-recipe.sh idua-base           (in the chroot, or on Idua)
#   RECIPES=~/idua/recipes install-recipe.sh name  (from a checkout elsewhere)
#
# A recipe (~/idua/recipes/<name>, see its README) is recipe.toml plus
# build.sh with build() and package(). Until pwpm builds recipes itself, this
# script does its job: it runs build() (if any) and then package(), both in
# an empty work folder, with
#   $srcdir    the recipe folder (for files the recipe ships)
#   $pkgdir    the package folder package() fills
#   $SOURCES   where downloaded source tarballs are (/sources)
#   $pkgname, $pkgver   from recipe.toml
# then uses recipe.toml as the package's pkg.def, and runs pwpm -b and -i.
# chroot-enter.sh copies the recipes to /sources/idua-recipes.
set -euo pipefail

name=${1:?usage: install-recipe.sh <recipe name>}
RECIPES=${RECIPES:-/sources/idua-recipes}
export SOURCES=${SOURCES:-/sources}
PKGS=${PKGS:-/sources/packages}
src=$RECIPES/$name
[ -f "$src/recipe.toml" ] && [ -f "$src/build.sh" ] ||
    { echo "No recipe at $src (it needs recipe.toml and build.sh)."; exit 1; }

field() { sed -n "s/^$1 *= *\"\{0,1\}\([^\"]*\)\"\{0,1\} *$/\1/p" "$src/recipe.toml" | head -n 1; }
pkg=$(field name) ver=$(field version) rel=$(field release) arch=$(field arch)

stage=$(mktemp -d "${TMPDIR:-/tmp}/recipe-$name.XXXXXX")
trap 'rm -rf "$stage"' EXIT
export srcdir=$src pkgdir=$stage/pkg pkgname=$pkg pkgver=$ver
mkdir "$pkgdir" "$stage/work"
(
    set -e
    cd "$stage/work"
    # shellcheck disable=SC1091
    source "$srcdir/build.sh"
    if declare -F build >/dev/null; then build; fi
    package
)
mkdir "$pkgdir/.pwpm"
cp "$src/recipe.toml" "$pkgdir/.pwpm/pkg.def"
# A git checkout carries its owner's umask: make modes predictable.
# Folders 755; files 755 if git has them executable, else 644.
find "$pkgdir/usr" -type d -exec chmod 755 {} +
find "$pkgdir/usr" -type f -perm /111 -exec chmod 755 {} +
find "$pkgdir/usr" -type f ! -perm /111 -exec chmod 644 {} +

mkdir -p "$PKGS"
(cd "$PKGS" && pwpm -b "$pkgdir/.pwpm/pkg.def")
pwpm -i "$PKGS/$pkg-$ver-$rel-$arch.pkg.tar.zst"
