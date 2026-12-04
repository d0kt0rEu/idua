# glslc 2026.3, as in BLFS (page glslc)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/shaderc-2026.3.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed '/build-version/d'   -i glslc/CMakeLists.txt            &&
    sed '/third_party/d'     -i CMakeLists.txt                  &&
    sed 's|SPIRV|glslang/&|' -i libshaderc_util/src/compiler.cc &&

    echo '"2026.3"' > glslc/src/build-version.inc
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr \
          -D CMAKE_BUILD_TYPE=Release  \
          -D SHADERC_SKIP_TESTS=ON     \
          -G Ninja ..
    ninja glslc/glslc
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -p "$pkgdir"/usr/bin
    install -vm755 glslc/glslc "$pkgdir"/usr/bin
}
