# Idua build log

Every command that changes the host or the LFS partition goes here, with one line on why.
Newest session at the bottom.

## Facts

| What | Value |
|------|-------|
| Book | LFS 13.1-systemd (published 2026-09-01) |
| Host | Arch Linux, Ryzen 7 9800X3D (8C/16T), 64 GB RAM, UEFI |
| GPU | RTX 5070 (Blackwell, open kernel modules only) |
| LFS partition | LABEL=idua, ext4, 200 GB, `nvme1n1p6` on the Samsung 990 EVO Plus 2TB (Windows disk). NVMe names swap between boots, so always use the label |
| Arch ESP | `nvme0n1p1`, 1 GB vfat, on the Intel 512 GB (Arch disk). mounted at `/boot`, 738 MB free of 1022 MB |
| limine.conf | `/boot/EFI/BOOT/limine.conf` |
| Host toolchain | GCC 16.2.1, Binutils 2.47, kernel 7.3.6; book's version-check all OK |
| 1 SBU | **21.1 s** (Binutils 2.47 pass 1, `-j16`; user 1m26.8s) |

## Session 1 — 2026-12-02

- Windows shrunk from Arch (ntfsresize + GParted), `idua` partition made; Windows boots fine after.
- Host packages installed, `host-check.sh` all OK.
- Arch ESP backed up to `~/backups/arch-esp-2026-12-02.tar`.
- Ch. 2.6–2.7: `lfs-env.sh`, `mount-lfs.sh` (LABEL=idua at /mnt/lfs).
- Ch. 3: `ch3-sources.sh`: 94 files, all md5sums match, 628 MB in `$LFS/sources`.
- Ch. 4: `ch4-setup.sh` (layout, lfs user, .bash_profile/.bashrc, MAKEFLAGS=-j16), `passwd lfs`, `/etc/bash.bashrc` moved to `.NOUSE`.
- Backup: `~/lfs-backups/idua-ch4-20261202-2236.tar.zst` (without sources).
- Repo pushed to github.com/d0kt0rEu/idua (public).
- Ch. 5.2: Binutils pass 1 built by hand, timed: real 21.1 s = 1 SBU.
- Ch. 5.3: GCC 16.2.0 pass 1 (with mpfr, gmp, mpc inside): real 2m37s = 7.5 SBU (book says 4.3).
- Ch. 5.4: Linux 7.1.8 API headers into $LFS/usr/include.
- Ch. 5.5: glibc 2.44 (fhs + upstream_fixes patches): real 41.6 s = 2.0 SBU (book 1.3). Toolchain sanity checks all as expected.
- Ch. 5.6: libstdc++ from GCC 16.2.0: real 16.6 s = 0.8 SBU (book 0.3). Backup: ~/lfs-backups/idua-ch5-20261203-1610.tar.zst (591 MB).
- Ch. 6: scripts/ch6.sh, all 17 packages (M4 … GCC pass 2) in ~6.5 min; GCC pass 2 212 s = 10.1 SBU (book 5.2). Times in $LFS/sources/ch6-logs/times.txt. Backup: idua-ch6-20261203-1622.tar.zst (1.2 GB).

```
# command
# why
```
