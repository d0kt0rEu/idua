# perl-xml-parser 2.59, as in BLFS (page perl-xml-parser)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/XML-Parser-2.59.tar.gz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"

}
