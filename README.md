# Idua Linux

A rolling, Arch-flavoured distro built from [Linux From Scratch 13.1-systemd](https://www.linuxfromscratch.org/lfs/view/13.1-systemd/),
with its own Rust package manager, **pwpm**, and COSMIC (Idua Dark theme) as the long-term desktop.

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

## Installing

Packages come from [ppr](https://github.com/d0kt0rEu/ppr) through pwpm (`pwpm -i neovim`, `pwpm -Uas`).
A new system goes in with [`scripts/idua-install.sh`](scripts/idua-install.sh), from any running Linux:
partition, mount the new root at `/mnt` and the EFI partition at `/mnt/boot`, then
`sudo ./idua-install.sh /mnt --user you`. UEFI only. It needs the whole base in ppr, which is the
next step (`docs/next.md`).

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
