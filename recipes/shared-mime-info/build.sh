# shared-mime-info 2.5.1, as in BLFS (page shared-mime-info)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/shared-mime-info-2.5.1.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    mkdir build &&
    cd    build &&

    meson setup --prefix=/usr         \
                --buildtype=release   \
                -D update-mimedb=true \
                -D build-tests=false  \
                -D build-spec=false   \
                .. &&
    ninja
    meson configure -D build-tests=true &&
    ninja test
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
}
