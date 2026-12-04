# doxygen 1.18.0, as in BLFS (page doxygen)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/doxygen-1.18.0.src.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    grep -rl '^#!.*python$' | xargs sed -i '1s/python/&3/'
    mkdir -v build &&
    cd       build &&

    cmake -G "Unix Makefiles"          \
          -D CMAKE_BUILD_TYPE=Release  \
          -D CMAKE_INSTALL_PREFIX=/usr \
          -D build_wizard=ON           \
          -D force_qt=Qt6              \
          -W no-author .. &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
    mkdir -p "$pkgdir"/usr/share/man/man1
    install -vm644 ../doc/*.1 "$pkgdir"/usr/share/man/man1
}
