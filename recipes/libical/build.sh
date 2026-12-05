# libical 4.0.5, as in BLFS (page libical)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/libical-4.0.5.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    cmake -D CMAKE_INSTALL_PREFIX=/usr  \
          -D CMAKE_BUILD_TYPE=Release   \
          -D LIBICAL_STATIC=NO          \
          -D LIBICAL_BUILD_DOCS=false   \
          -D LIBICAL_GLIB_VAPI=false     \
          -D LIBICAL_JAVA_BINDINGS=OFF  \
          -D LIBICAL_GOBJECT_INTROSPECTION=true \
          .. &&
    make -j1
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
