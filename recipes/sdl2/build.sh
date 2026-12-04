# sdl2 2.32.70, as in BLFS (page sdl2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/sdl2-compat-2.32.70.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr   \
          -D CMAKE_BUILD_TYPE=Release    \
          -D CMAKE_SKIP_INSTALL_RPATH=ON \
          -D SDL2COMPAT_STATIC=OFF       \
          -D SDL2COMPAT_TESTS=OFF        \
          -W no-author -G Ninja ..       &&

    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    rm -vf "$pkgdir"/usr/lib/libSDL2_test.a
}
