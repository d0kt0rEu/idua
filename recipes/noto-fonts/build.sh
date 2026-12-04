# noto-fonts 0, as in BLFS (page noto-fonts)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/Noto-hinted.zip"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    install -d -m755         /usr/share/fonts/noto   &&
    unzip Noto-hinted.zip -d /usr/share/fonts/noto   &&
    chmod 0644               /usr/share/fonts/noto/* &&
    fc-cache
    install -d -m755         /usr/share/fonts/noto                                 &&
    cp -v LICENSE hinted/*.ttf unhinted/NotoSansSymbols*.ttf /usr/share/fonts/noto &&
    rm -v /usr/share/fonts/noto/Noto*UI*                                           &&
    chmod 0644               /usr/share/fonts/noto/*                               &&
    fc-cache
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"

}
