# Kernel

Idua's own config, built up from `defconfig`, **one commit per change** so every option has a reason in git.

- NVMe, ext4 and vfat built in → no initramfs. Other drivers as modules.
- `CONFIG_UNIX98_PTYS=y` (the LFS book requires it).
- sched_ext enabled, to try schedulers later.
- `linux` and `nvidia-open` (RTX 5070, Blackwell: open modules only) are built and updated as a pair.
- Boot: Limine on Arch's EFI partition. Idua's kernel goes in its own folder there plus an entry in
  `limine.conf`. A pwpm trigger installs each new kernel and keeps the previous one as a fallback entry.

## The config

`make defconfig` for x86-64, then these fragments on top (`ch10.sh` merges them and
stops if any line didn't make it into the final config):

| file | what |
|---|---|
| `base.config` | the LFS book's options (10.3), systemd's needs, `-idua` version suffix, zstd modules |
| `boot.config` | built in, so any machine reaches its root without an initramfs: NVMe, Intel VMD, SATA, USB storage, virtio, ext4, a USB keyboard |
| `hw.config` | common hardware as modules: AMD/NVIDIA/Intel GPUs, Realtek/Intel Ethernet, Intel/MediaTek/Realtek Wi-Fi, Bluetooth, HD and USB audio, sensors |
| `perf.config` | generic desktop settings: 1000 Hz, full preemption (`preempt=lazy` to compare), amd-pstate/intel_pstate + schedutil, THP on madvise |

Generic on purpose: no `-march=native`, nothing only this PC needs. Machine-specific bits
(root PARTUUID, the GPU blacklist until linux-firmware exists) live in the Limine entry
that `scripts/boot-idua.sh` writes, not here.

Not yet: sched_ext needs BTF, which needs `pahole` (dwarves) at build time. It comes
with the performance round after the first boot.
