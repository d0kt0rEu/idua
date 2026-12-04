# protobuf 35.1, as in BLFS (page protobuf)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/protobuf-35.1.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr      \
          -D CMAKE_BUILD_TYPE=Release       \
          -D CMAKE_SKIP_INSTALL_RPATH=ON    \
          -D protobuf_BUILD_TESTS=OFF       \
          -D protobuf_BUILD_SHARED_LIBS=ON  \
          -G Ninja ..                       &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
