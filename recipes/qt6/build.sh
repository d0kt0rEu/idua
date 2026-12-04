# qt6 6.11.2, as in BLFS (page qt6)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/qt-everywhere-src-6.11.2.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    rm -rf qtwebengine qt3d qtquick3dphysics qtopcua
    ./configure -prefix $QT6PREFIX   \
                -release             \
                -sysconfdir /etc/xdg \
                -dbus-linked         \
                -openssl-linked      \
                -system-sqlite       \
                -nomake examples     \
                -no-rpath            \
                -no-sbom             \
                -journald            &&
    ninja
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    DESTDIR="$pkgdir" ninja install
    find $QT6PREFIX/ -name \*.prl -exec sed -i -e '/^QMAKE_PRL_BUILD_DIR/d' {} \;
    pushd qttools/src
    install -v -Dm644 assistant/assistant/images/assistant-128.png "$pkgdir"/usr/share/pixmaps/assistant-qt6.png
    install -v -Dm644 designer/src/designer/images/designer.png "$pkgdir"/usr/share/pixmaps/designer-qt6.png
    install -v -Dm644 linguist/linguist/images/icons/linguist-128-32.png "$pkgdir"/usr/share/pixmaps/linguist-qt6.png
    install -v -Dm644 qdbus/qdbusviewer/images/qdbusviewer-128.png "$pkgdir"/usr/share/pixmaps/qdbusviewer-qt6.png
    popd
    mkdir -p "$pkgdir/usr/share/applications"
    cat > "$pkgdir"/usr/share/applications/assistant-qt6.desktop << EOF
[Desktop Entry]
Name=Qt6 Assistant
Comment=Shows Qt6 documentation and examples
Exec=$QT6PREFIX/bin/assistant
Icon=assistant-qt6.png
Terminal=false
Encoding=UTF-8
Type=Application
Categories=Qt;Development;Documentation;
EOF
    mkdir -p "$pkgdir/usr/share/applications"
    cat > "$pkgdir"/usr/share/applications/designer-qt6.desktop << EOF
[Desktop Entry]
Name=Qt6 Designer
GenericName=Interface Designer
Comment=Design GUIs for Qt6 applications
Exec=$QT6PREFIX/bin/designer
Icon=designer-qt6.png
MimeType=application/x-designer;
Terminal=false
Encoding=UTF-8
Type=Application
Categories=Qt;Development;
EOF
    mkdir -p "$pkgdir/usr/share/applications"
    cat > "$pkgdir"/usr/share/applications/linguist-qt6.desktop << EOF
[Desktop Entry]
Name=Qt6 Linguist
Comment=Add translations to Qt6 applications
Exec=$QT6PREFIX/bin/linguist
Icon=linguist-qt6.png
MimeType=text/vnd.trolltech.linguist;application/x-linguist;
Terminal=false
Encoding=UTF-8
Type=Application
Categories=Qt;Development;
EOF
    mkdir -p "$pkgdir/usr/share/applications"
    cat > "$pkgdir"/usr/share/applications/qdbusviewer-qt6.desktop << EOF
[Desktop Entry]
Name=Qt6 QDbusViewer
GenericName=D-Bus Debugger
Comment=Debug D-Bus applications
Exec=$QT6PREFIX/bin/qdbusviewer
Icon=qdbusviewer-qt6.png
Terminal=false
Encoding=UTF-8
Type=Application
Categories=Qt;Development;Debugger;
EOF
}
