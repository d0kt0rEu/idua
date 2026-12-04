# Next: what's ready, and what to run

(Updated 2026-12-04 morning: GitHub Actions builds, ~330 recipes, see docs/ppr-builds.md.)

Written overnight (2026-12-03 → 04). Everything below is committed on the `night` branch of my copy
and delivered to `~/idua` once the desktop app is back on Arch.

## What's new

| | |
|---|---|
| **pwpm 0.2.2** | names an unknown option; an empty `--root` trusts the running system's keys; install scripts run after *all* of a command's packages are in place (needed to install a whole system: glibc's script needs bash); plain output on the Linux console (16 colours, `[####----]`, ASCII spinner) |
| **Kernel 7.1.8-5** | installs itself: its script runs `idua-kernel install` (new in idua-base 4-5): depmod, copies the kernel to the EFI partition, rewrites Idua's Limine entries, removes kernels whose modules are gone. In the build chroot (no EFI partition) it only runs depmod; `boot-idua.sh` still does the rest from Arch |
| **Neovim 0.12.7** | recipe; its libraries (LuaJIT, libuv, luv, lpeg, tree-sitter + parsers...) are built in from 14 checked copies, offline. **Test-built here**: `nvim --version` works, tree-sitter parsers load, only libc/libm/libgcc_s linked |
| **CMake 4.4.2** | recipe (BLFS; libarchive and libuv bundled). Neovim needs it to build. **Test-built here** with the recipe as written: `cmake --version` 4.4.2, builds a project with Ninja |
| **Boot recipes** | limine 12.11.3 (UEFI, built with GCC: test-built here), nasm, popt, efivar, efibootmgr (BLFS) |
| **idua-install.sh** | installs Idua from ppr onto mounted partitions, from any Linux. Tested on loop disks with a stand-in pwpm (see "Not tested yet") |
| **idua-system** | one package that pulls in the whole system (all 80 chapter 8 packages + idua-base, pwpm, kernel, firmware, Limine, efibootmgr, certificates, curl, iwd, sudo) |
| **repack-scripts.sh** | gives chapter 8's packages the install scripts they were built without (owners, ldconfig, info manuals, `/etc` links/folders, found from this system and the chapter 8 logs). Payload unchanged, release + 1. Tested on a fake system |
| recipes | `[depends] build = [...]`; a source can be saved under its own `file` name; `fetch-sources.sh` prints the sha256 of unchecked downloads too |

## Run, in this order (on Arch)

```bash
chmod +x ~/idua/scripts/*.sh
cd ~/idua && git status            # the night's files, ready to commit (at the end)
```

**1. pwpm 0.2.2 into Idua and ppr**
```bash
~/idua/scripts/pack-pwpm.sh && ~/idua/scripts/publish.sh pwpm
```

**2. Sources for the new recipes**
```bash
sudo ~/idua/scripts/fetch-sources.sh nasm limine popt efivar efibootmgr cmake neovim
```
Send me the output: the sha256 lines for neovim's tarball and efivar's patch go into the recipes.

**3. In the chroot**
```bash
sudo ~/idua/scripts/chroot-enter.sh
/sources/install-recipe.sh idua-base                   # 4-5: idua-kernel
/sources/ch10.sh                                       # kernel 7.1.8-5 (rebuilds, ~10 min)
for r in nasm limine popt efivar efibootmgr cmake neovim; do /sources/install-recipe.sh $r || break; done
/sources/repack-scripts.sh                             # shows what each base package's script would be
```
Send me `repack-scripts.sh`'s output before `--apply`: I want to see the scripts and the list of
`/etc` entries no log explains, and decide those with you. Then:
```bash
/sources/repack-scripts.sh --apply
/sources/install-recipe.sh idua-system
/sources/install-recipe.sh base-devel          # what every build starts from (GitHub Actions too)
exit
sudo ~/idua/scripts/boot-idua.sh                       # the -5 kernel onto the EFI partition
```

**4. Publish everything** (linux-firmware is ~1 GB at zstd -19: give it a while)
```bash
~/idua/scripts/publish.sh idua-base linux linux-firmware nasm limine popt efivar efibootmgr cmake neovim
~/idua/scripts/publish.sh $(~/idua/pwpm/target/release/pwpm -l --root /mnt/lfs | cut -d' ' -f1)   # the base, and idua-system
```

**4b. Let GitHub build the rest** (docs/ppr-builds.md): add the two secrets, then push.
```bash
gh secret set PPR_SIGNING_KEY -R d0kt0rEu/idua < ~/.config/pwpm/ppr.key
# a fine-grained token for d0kt0rEu/ppr only, Contents: Read and write
# (github.com/settings/personal-access-tokens/new), then:
gh secret set PPR_TOKEN -R d0kt0rEu/idua
```
The push of the new recipes starts the first run (Actions tab). It builds ~330 recipes over several
chained runs; the heavy ones, if any, wait for `sudo ~/idua/scripts/ppr-build.sh --heavy` on your PC.

**5. On Idua (real hardware)**
```bash
sudo pwpm -Uas                     # everything already matches: "up to date"
sudo idua-kernel list              # 7.1.8-idua (on /boot)
sudo idua-kernel install 7.1.8-idua   # rewrites Idua's Limine entries itself; reboot to check
sudo pwpm -i neovim && nvim
```

**6. The installer, for real, in a VM**: a 20 GB virtual disk (EFI + ext4), `idua-install.sh` onto it
with `--no-nvram` (this PC's firmware menu stays untouched), then the disk boots in QEMU with UEFI (OVMF):
```bash
sudo pacman -S --needed qemu-desktop edk2-ovmf dosfstools
sudo ~/idua/scripts/vm-install-test.sh          # install, then boot it in a window
sudo ~/idua/scripts/vm-install-test.sh --boot   # boot it again later
```

Then commit:
```bash
cd ~/idua && git add -A && git update-index --chmod=+x scripts/*.sh recipes/idua-base/files/usr/bin/idua-kernel && git commit -m "Night work: pwpm 0.2.2, self-installing kernel (idua-kernel), Neovim, CMake, Limine and efibootmgr recipes, idua-install.sh, idua-system, repack-scripts.sh" && git push
```

## Not tested yet

- **idua-install.sh end to end**: needs the base in ppr (step 4). Tested so far on loop disks with a
  stand-in pwpm and printed (not run) chroot commands: layout, fstab, settings, Limine config (new,
  and kept when Limine is there), Windows entry, fallback loader kept when another one is there,
  refusals. The pwpm download and its signature check ran against the real ppr, and a tampered index
  was refused.
- **efibootmgr / efivar builds**: efivar's BLFS patch couldn't be downloaded here; efivar built and
  installed with `DESTDIR` without it.
- **idua-kernel on real hardware**: tested against a fake EFI folder; step 5 is the real test.
- **repack-scripts.sh on the real chroot**: tested on a fake system; its dry run (step 3) is the check.
