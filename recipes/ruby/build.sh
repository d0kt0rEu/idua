# ruby 4.0.6, as in BLFS (page ruby)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/ruby-4.0.6.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    ./configure --prefix=/usr         \
                --disable-rpath       \
                --enable-shared       \
                --without-valgrind    \
                --without-baseruby    \
                ac_cv_func_qsort_r=no \
                --docdir=/usr/share/doc/ruby-4.0.6 &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    XDG_DATA_HOME=/tmp make DESTDIR="$pkgdir" install
}
