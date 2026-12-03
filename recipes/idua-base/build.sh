# idua-base has nothing to build: package() copies its files.
#   files/usr/share/factory/etc/  the /etc config files (listed in recipe.toml)
#   files/usr/lib/os-release       the distro's name (/etc/os-release links here)
#   files/usr/lib/systemd/         wired DHCP, boot messages kept on tty1,
#                                  Idua's systemd presets (system-preset/80-idua.preset)
package() {
    cp -a "$srcdir/files/." "$pkgdir/"
    # skel's dotfiles are kept without their dot in the repo (visible in a
    # file manager, and some tools won't write files named .bashrc)
    local skel=$pkgdir/usr/share/factory/etc/skel
    mv "$skel/bashrc" "$skel/.bashrc"
    mv "$skel/bash_profile" "$skel/.bash_profile"
}
