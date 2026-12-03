# linux-firmware: nothing to compile, the build unpacks and package() copies.
# $SOURCES, $pkgver and $pkgdir come from install-recipe.sh.
# shellcheck shell=bash disable=SC2154

build() {
    tar -xf "$SOURCES/linux-firmware-$pkgver.tar.xz"
}

package() {
    cd "linux-firmware-$pkgver" || return
    # Every file WHENCE lists, compressed with zstd (.zst). The kernel
    # unpacks them itself (CONFIG_FW_LOADER_COMPRESS_ZSTD in kernel/base.config).
    make DESTDIR="$pkgdir" FIRMWAREDIR=/usr/lib/firmware install-zst

    # Upstream's "make dedup" needs rdfind, which Idua doesn't have. This does
    # the same: identical files become relative symlinks to the first one
    # (in sorted order, so every build gives the same result).
    python3 - "$pkgdir/usr/lib/firmware" << "PYEOF"
import hashlib, os, sys
root = sys.argv[1]
first, links, saved = {}, 0, 0
for d, dirs, files in os.walk(root):
    dirs.sort()
    for f in sorted(files):
        p = os.path.join(d, f)
        if os.path.islink(p):
            continue
        with open(p, "rb") as fh:
            h = hashlib.sha256(fh.read()).hexdigest()
        if h in first:
            saved += os.path.getsize(p)
            os.remove(p)
            os.symlink(os.path.relpath(first[h], d), p)
            links += 1
        else:
            first[h] = p
print(f"dedup: {links} duplicate files became symlinks, {saved / 1048576:.1f} MiB saved")
PYEOF

    # The licences: WHENCE says which applies to which file. Recent releases
    # keep them in LICENSES/, older ones as LICENCE.* / LICENSE.* at the top.
    local lic=$pkgdir/usr/share/licenses/linux-firmware f
    install -Dm644 WHENCE -t "$lic"
    for f in LICENSE LICENCE.* LICENSE.*; do
        if [ -f "$f" ]; then install -m644 "$f" -t "$lic"; fi
    done
    if [ -d LICENSES ]; then cp -r LICENSES "$lic/"; fi
}
