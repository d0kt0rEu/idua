# rsync 3.5.0, as in BLFS (page rsync)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/rsync-3.5.0.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr    \
                --disable-xxhash \
                --without-included-zlib &&
    make
    make check
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    getent group rsyncd >/dev/null || groupadd -g 48 rsyncd
    getent passwd rsyncd >/dev/null || useradd -c "rsyncd Daemon" -m -d /home/rsync -g rsyncd      -s /bin/false -u 48 rsyncd
    make DESTDIR="$pkgdir" install
}

post_install() {
    getent group rsyncd >/dev/null || groupadd -g 48 rsyncd
    getent passwd rsyncd >/dev/null || useradd -c "rsyncd Daemon" -m -d /home/rsync -g rsyncd      -s /bin/false -u 48 rsyncd
}
