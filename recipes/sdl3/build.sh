# sdl3 3.4.14, as in BLFS (page sdl3)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/SDL3-3.4.14.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/SDL3-3.4.14-upstream_fixes-1.patch"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr \
          -D CMAKE_BUILD_TYPE=Release  \
          -D SDL_TEST_LIBRARY=OFF      \
          -D SDL_STATIC=OFF            \
          -D SDL_RPATH=OFF             \
          -W no-author -G Ninja ..     &&

    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
