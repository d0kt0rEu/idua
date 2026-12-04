# spirv-llvm-translator 22.1.5, as in BLFS (page spirv-llvm-translator)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/SPIRV-LLVM-Translator-22.1.5.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr                   \
          -D CMAKE_BUILD_TYPE=Release                    \
          -D BUILD_SHARED_LIBS=ON                        \
          -D CMAKE_SKIP_INSTALL_RPATH=ON                 \
          -D LLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR=/usr \
          -G Ninja ..                                    &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
