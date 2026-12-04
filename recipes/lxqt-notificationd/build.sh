# lxqt-notificationd 2.4.0, as in BLFS (page lxqt-notificationd)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/lxqt-notificationd-2.4.0.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_BUILD_TYPE=Release  \
          -D CMAKE_INSTALL_PREFIX=/usr \
          ..                           &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
