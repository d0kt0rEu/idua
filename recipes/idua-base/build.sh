# idua-base has nothing to build: package() copies its files.
#   files/usr/share/factory/etc/  the /etc config files
#   files/usr/lib/os-release       the distro's name (/etc/os-release links here)
#   files/usr/lib/systemd/         DHCP for wired (en*) and Wi-Fi (wl*) cards,
#                                  boot messages kept on tty1, and Idua's
#                                  systemd presets (system-preset/80-idua.preset)
#   files/usr/bin/idua-kernel      puts a kernel on the EFI partition and in
#                                  Limine's menu (the linux package runs it)
#   files/usr/share/pwpm/keys/     ppr.pub, the key pwpm checks the online
#                                  repo's index with (scripts/publish.sh --setup)
# shellcheck shell=bash disable=SC2154
package() {
    # Owner root (a checkout belongs to its user). Modes are set here, not
    # taken from the checkout: a checkout's modes depend on its umask and on
    # whatever wrote the files, and a 0600 network file is one networkd (not
    # root) can't read. Only usr/bin holds programs.
    cp -R --no-preserve=mode,ownership "$srcdir/files/." "$pkgdir/"
    chmod -R u=rwX,go=rX "$pkgdir"
    chmod 755 "$pkgdir"/usr/bin/*
    # skel's dotfiles are kept without their dot in the repo (visible in a
    # file manager, and some tools won't write files named .bashrc)
    local skel=$pkgdir/usr/share/factory/etc/skel
    mv "$skel/bashrc" "$skel/.bashrc"
    mv "$skel/bash_profile" "$skel/.bash_profile"
}
