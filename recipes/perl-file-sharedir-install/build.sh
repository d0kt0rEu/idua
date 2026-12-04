# perl-file-sharedir-install 0.14, as in BLFS (page perl-file-sharedir-install)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/File-ShareDir-Install-0.14.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"

}
