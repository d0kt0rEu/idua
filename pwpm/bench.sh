#!/bin/bash
# Quick speed test for pwpm -b.
#   ./bench.sh          100 MB test package
#   ./bench.sh 300      300 MB
#   ./bench.sh 300 --repo   same, packed at the repo level (zstd 19)
#   PWPM_JOBS=8 ./bench.sh   force pwpm to use 8 threads
#   PWPM_FRAME_MS=1000 ./bench.sh   draw the map at most once a second
#
# Makes a throwaway package (half random data, half text, like a real mix of
# binaries and docs) and packs it five times:
#   warm-up (not counted), then piped, map, map, piped
#   piped:  no animation at all
#   map:    with the map on screen
# A laptop slows down as it heats up. The warm-up gets it hot first, and the
# piped/map/map/piped order puts each kind once early and once late, so the
# average of each pair cancels out the heating. They should come out about
# the same, because the map must not add time.
set -euo pipefail

MB=${1:-100}
shift || true   # anything after the size goes to pwpm, e.g. --repo
EXTRA=("$@")
cd "$(dirname "$0")"
cargo build --release -q
PWPM=$PWD/target/release/pwpm

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT          # always clean up, even on Ctrl+C
pkg=$work/bench
mkdir -p "$pkg/.pwpm" "$pkg/usr/lib" "$pkg/usr/share/doc/bench"

cat > "$pkg/.pwpm/pkg.def" << EOF
format = 1

[package]
name    = "bench"
version = "1.0"
release = 1
arch    = "x86_64"
system  = false
license = "GPL-3.0-or-later"

[meta]
files = "files.tsv"
EOF

echo "making a ${MB} MB test package..."
half=$((MB / 2))
# Random data: zstd can't shrink it (like already-compressed files).
for i in $(seq 1 8); do
    head -c $((half * 1024 * 1024 / 8)) /dev/urandom > "$pkg/usr/lib/lib$i.so"
done
# Text: compresses very well (like docs and scripts).
for i in $(seq 1 40); do
    seq 1 $((half * 1024 * 1024 / 40 / 7)) > "$pkg/usr/share/doc/bench/page$i.txt"
done
du -sh "$pkg/usr" | cut -f1 | sed 's/^/size: /'
echo "cpu threads: $(nproc), pwpm threads: ${PWPM_JOBS:-auto (all but 1)}"
echo "zstd level: $([[ " ${EXTRA[*]} " == *" --repo "* ]] && echo "19 (--repo)" || echo "3 (local)")"
if [ -n "${PWPM_FRAME_MS:-}" ]; then
    echo "time between frames: $PWPM_FRAME_MS ms"
else
    echo "time between frames: 250 ms (1000 ms while packing)"
fi
echo

# run <label> <command...>: time one pwpm run, add the seconds to results.<label>
run() {
    local label=$1; shift
    rm -f "$pkg/.pwpm/files.tsv" "$work"/*.pkg.tar.zst
    local start end
    start=$(date +%s.%N)
    (cd "$work" && "$@")
    end=$(date +%s.%N)
    awk -v s="$start" -v e="$end" 'BEGIN { print e - s }' >> "$work/times.$label"
}

piped() { run piped bash -c '"$0" "$@" > /dev/null' "$PWPM" -b "$pkg/.pwpm/pkg.def" "${EXTRA[@]}"; }
map() { run map "$PWPM" -b "$pkg/.pwpm/pkg.def" "${EXTRA[@]}"; }
run warmup bash -c '"$0" "$@" > /dev/null' "$PWPM" -b "$pkg/.pwpm/pkg.def" "${EXTRA[@]}"
piped; map; map; piped

echo
out=$(du -h "$work"/bench-*.pkg.tar.zst | cut -f1)
for label in piped map; do
    # the average of the two runs
    avg=$(awk '{ sum += $1 } END { print sum / NR }' "$work/times.$label")
    awk -v l="$label" -v t="$avg" -v mb="$MB" -v out="$out" \
        'BEGIN { printf "%-6s %6.1f s  %6.1f MB/s  -> %s  (average of 2)\n", l, t, mb / t, out }'
done
awk 'FNR == 1 { f++ } { t[f] += $1 } END { printf "map costs %+.1f%%\n", (t[2] - t[1]) / t[1] * 100 }' \
    "$work/times.piped" "$work/times.map"
