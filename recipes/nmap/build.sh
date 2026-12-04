# nmap 7.991, as in BLFS (page nmap)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/nmap-7.991.tar.bz2"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    sed -ri Makefile.in \
        -e 's#-m build#& --no-isolation#'  \
        -e '/pip install/s#(ZENMAP|NDIFF)DIR\)/#&dist/*.whl#'
    sed 's/, "setuptools-gettext"//' -i zenmap/pyproject.toml
    sed '/py-modules/s/f"/&, "Version"/' -i ndiff/pyproject.toml
    ./configure --prefix=/usr &&
    make
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    make DESTDIR="$pkgdir" install
}
