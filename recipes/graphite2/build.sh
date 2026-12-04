# graphite2 1.3.14, as in BLFS (page graphite2)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/graphite2-1.3.14.tgz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -i '/cmptest/d' tests/CMakeLists.txt
    sed -i '/cmake_policy(SET CMP0012 NEW)/d' CMakeLists.txt &&
    sed -i 's/PythonInterp/Python3/' CMakeLists.txt          &&
    find . -name CMakeLists.txt | xargs sed -i 's/VERSION 2.8.0 FATAL_ERROR/VERSION 4.0.0/'
    sed -i '/Font.h/i #include <cstdint>' tests/featuremap/featuremaptest.cpp
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr .. &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
