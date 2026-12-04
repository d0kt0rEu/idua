#!/bin/bash
# Download the sources recipes need, and check them.
#   sudo ~/idua/scripts/fetch-sources.sh curl git    those recipes
#   sudo ~/idua/scripts/fetch-sources.sh             every recipe
#
# Runs on Arch (Idua has no curl until its own recipe is in). Files go to
# /mnt/lfs/sources, where install-recipe.sh looks for them inside.
# Each [[source]] in a recipe.toml has a url, and a sha256 and/or md5:
#   sha256  checked; the normal case
#   md5     checked, for a file whose sha256 isn't recorded yet (BLFS
#           publishes md5 sums): prints its sha256 to add to the recipe
#   neither the file is taken as the HTTPS download gives it (for files
#           that change, like Mozilla's certificate list)
#   file     optional: the name to keep it under (for URLs ending in a bare
#            v1.2.3.tar.gz, like GitHub's archives)
#   mirrors  optional list of other URLs for the same file, tried in order
#            when url fails (the checksum makes any mirror as good as url)
# A file already there is checked again, not downloaded again.
set -euo pipefail

here=$(dirname "$(readlink -f "$0")")
RECIPES=${RECIPES:-$here/../recipes}
SOURCES=${SOURCES:-/mnt/lfs/sources}
[ -d "$SOURCES" ] || { echo "$SOURCES doesn't exist: is /mnt/lfs mounted? (sudo $here/mount-lfs.sh)"; exit 1; }

if [ $# -eq 0 ]; then
    for d in "$RECIPES"/*/recipe.toml; do
        d=${d%/recipe.toml}
        set -- "$@" "${d##*/}"
    done
fi

failed=0
check() { # $1: a downloaded file; true if it matches the recipe's checksum (or there is none)
    if [ -n "$sha" ]; then echo "$sha  $1" | sha256sum -c --quiet >/dev/null 2>&1
    elif [ -n "$md5" ]; then echo "$md5  $1" | md5sum -c --quiet >/dev/null 2>&1
    else true; fi
}
for name in "$@"; do
    toml=$RECIPES/$name/recipe.toml
    [ -f "$toml" ] || { echo "✗ no recipe $name"; failed=1; continue; }
    while IFS='|' read -r url sha md5 fname mirrors; do
        fname=${fname:-${url##*/}}
        file=$SOURCES/$fname
        if [ -f "$file" ] && ! check "$file"; then
            echo "✗ $name: $fname doesn't match its checksum: downloading it again"; rm -f "$file"
        fi
        if [ ! -f "$file" ]; then
            # each URL in turn until one gives the right file (a site can
            # answer with an error page, or block a build server)
            for u in "$url" $mirrors; do
                echo "↓ $name: $u"
                if curl -fL --retry 2 --connect-timeout 15 -o "$file.part" "$u"; then
                    check "$file.part" && { mv "$file.part" "$file"; break; }
                    echo "  ✗ not the right file (checksum): trying the next URL"
                fi
                rm -f "$file.part"
            done
            [ -f "$file" ] || { echo "✗ $name: download failed ($fname)"; failed=1; continue; }
        fi
        if [ -n "$sha" ]; then
            echo "✓ $name: $fname (sha256)"
        elif [ -n "$md5" ]; then
            echo "✓ $name: $fname (md5); its sha256, for the recipe:"
            echo "      sha256 = \"$(sha256sum "$file" | cut -d' ' -f1)\""
        else
            echo "✓ $name: $fname (no checksum: taken as downloaded over HTTPS); its sha256, if it never changes:"
            echo "      sha256 = \"$(sha256sum "$file" | cut -d' ' -f1)\""
        fi
    done < <(awk '/^\[\[source\]\]/ { if (u != "") print u "|" s "|" m "|" f "|" r; u = s = m = f = r = ""; t = 1; next }
                  /^\[/ { if (u != "") print u "|" s "|" m "|" f "|" r; u = s = m = f = r = ""; t = 0; next }
                  t && /^mirrors *=/ { inm = 1 }
                  t && inm { l = $0; while (match(l, /"[^"]*"/)) { r = r " " substr(l, RSTART + 1, RLENGTH - 2); l = substr(l, RSTART + RLENGTH) }
                             if ($0 ~ /\]/) inm = 0; next }
                  t && /^file *=/ { f = $0; sub(/^[^"]*"/, "", f); sub(/".*$/, "", f) }
                  t && /^url *=/ { u = $0; sub(/^[^"]*"/, "", u); sub(/".*$/, "", u) }
                  t && /^sha256 *=/ { s = $0; sub(/^[^"]*"/, "", s); sub(/".*$/, "", s) }
                  t && /^md5 *=/ { m = $0; sub(/^[^"]*"/, "", m); sub(/".*$/, "", m) }
                  END { if (u != "") print u "|" s "|" m "|" f "|" r }' "$toml")
done
exit $failed
