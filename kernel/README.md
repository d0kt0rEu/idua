# Kernel

Idua's own config, built up from `defconfig`, **one commit per change** so every option has a reason in git.

- NVMe, ext4 and vfat built in → no initramfs. Other drivers as modules.
- `CONFIG_UNIX98_PTYS=y` (the LFS book requires it).
- sched_ext enabled, to try schedulers later.
- `linux` and `nvidia-open` (RTX 5070, Blackwell: open modules only) are built and updated as a pair.
- Boot: Limine on Arch's EFI partition. Idua's kernel goes in its own folder there plus an entry in
  `limine.conf`. A pwpm trigger installs each new kernel and keeps the previous one as a fallback entry.

The config file lands here in LFS chapter 10.
