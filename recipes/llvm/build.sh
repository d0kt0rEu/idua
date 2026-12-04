# llvm 22.1.8, as in BLFS (page llvm)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/llvm-project-22.1.8.src.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    patch -Np1 -i "$SOURCES/llvm-22.1.8-upstream_fix-1.patch"
    grep -rl '#!.*python$' | xargs sed -i '1s/python$/python3/'
    mkdir -v llvm/build &&
    cd       llvm/build &&

    CC=gcc CXX=g++                               \
    cmake -D CMAKE_INSTALL_PREFIX=/usr           \
          -D CMAKE_SKIP_INSTALL_RPATH=ON         \
          -D LLVM_ENABLE_FFI=ON                  \
          -D CMAKE_BUILD_TYPE=Release            \
          -D LLVM_BUILD_LLVM_DYLIB=ON            \
          -D LLVM_LINK_LLVM_DYLIB=ON             \
          -D LLVM_ENABLE_RTTI=ON                 \
          -D LLVM_TARGETS_TO_BUILD="host;AMDGPU" \
          -D LLVM_ENABLE_PROJECTS=clang          \
          -D LLVM_ENABLE_RUNTIMES=compiler-rt    \
          -D LLVM_BINUTILS_INCDIR=/usr/include   \
          -D LLVM_INCLUDE_BENCHMARKS=OFF         \
          -D LLVM_PARALLEL_LINK_JOBS=2           \
          -D CLANG_DEFAULT_PIE_ON_LINUX=ON       \
          -D CLANG_CONFIG_FILE_SYSTEM_DIR=/etc/clang \
          -W no-author -G Ninja ..               &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -pv "$pkgdir"/etc/clang
    for i in clang clang++; do
    echo -fstack-protector-strong > "$pkgdir"/etc/clang/$i.cfg
    done
    DESTDIR="$pkgdir" ninja install
}
