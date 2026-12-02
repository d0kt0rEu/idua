# Idua Linux

A rolling, Arch-flavoured distro built from [Linux From Scratch 13.1-systemd](https://www.linuxfromscratch.org/lfs/view/13.1-systemd/),
with its own Rust package manager, **pwpm**, and COSMIC (Idua Dark theme) as the long-term desktop.

Learning first, daily driver later, something to show off. For me and friends.

## Layout

| Folder     | What lives there |
|------------|------------------|
| `pwpm/`    | The package manager (Rust, static binary) |
| `recipes/` | Package recipes: `recipe.toml` + `build.sh` per package |
| `kernel/`  | Idua's kernel config, built up from defconfig, one commit per change |
| `theme/`   | Idua Dark (COSMIC) and other branding |
| `docs/`    | Build log, session notes, later the wiki |
| `scripts/` | Helper scripts for the LFS build on the Arch host |

## Milestones

- **v0.1** boots to a shell
- **v0.2** pwpm manages the system
- **v0.3** networking and SSH
- **v0.4** graphics on NVIDIA
- **v1.0** a COSMIC live ISO with an installer

## Differences from the LFS book

- Boots with **Limine** (reusing Arch's EFI partition), not GRUB from chapter 10.
- No initramfs: NVMe, ext4 and vfat are built into the kernel.
- Chapter 8 packages install through `DESTDIR` and are packed with `pwpm -b`, so the system is tracked from the start.
- x86_64 without multilib: Steam and Wine come as Flatpaks.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
