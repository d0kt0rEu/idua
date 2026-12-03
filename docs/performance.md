# Performance notes

Measure, change one thing, measure again. Boot numbers come from
`systemd-analyze`; changes are tried in QEMU first (`scripts/qemu-idua.sh`),
then once on real hardware.

## Boot, December 2026

### QEMU (4 vCPUs, KVM, virtio disk; kernel straight from QEMU, no firmware or loader)

| step | kernel | userspace | total |
|---|---|---|---|
| first measurement (fresh image) | 0.555 s | 5.497 s | 6.05 s |
| same image booted again | 0.537 s | 1.316 s | 1.85 s |
| `quiet` | 0.310 s | 1.463 s | 1.77 s |
| binfmt_misc automount masked | 0.309 s | 1.115 s | 1.42 s |
| + var-lib-machines.mount out of boot | 0.303 s | 0.448 s | **0.75 s** |

What each one was:

- **Fresh image (5 s):** not Idua. `mkfs.ext4` leaves inode-table zeroing to
  a background thread after the first mount (`ext4lazyinit`), which made
  journal-flush and random-seed wait on the disk. `qemu-idua.sh` now builds
  images with `lazy_itable_init=0,lazy_journal_init=0`.
- **Console (0.23 s of kernel time):** every message went to the console.
  Kernel 7.1.8-3: console log level 4; Limine's main entry adds `quiet`.
- **binfmt_misc (about 1 s):** systemd mounts it on first access through an
  automount. Sandboxed services (udevd, resolved, timesyncd, oomd, userdbd,
  nsresourced) touch it while setting up `/proc/sys` and all waited until
  it was mounted. Found with `systemd.log_level=debug`: every service forked
  at about 2.42 s, its program only started right after the binfmt_misc
  mount at 3.35 s. Fix: Idua's systemd package drops the automount, and
  idua-base's preset (`80-idua.preset`) mounts binfmt_misc at boot.
  (Building binfmt_misc as a module doesn't help: the kernel creates
  `/proc/sys/fs/binfmt_misc` whenever it's enabled at all.)
- **var-lib-machines.mount (about 1 s):** the old container-image mount, pulled
  in by machines.target and remote-fs.target. It had nothing to wait for and
  still started a second late; not explained yet. Fix: machines.target is
  off by default (preset), and the systemd package drops its
  remote-fs.target link.

### Real hardware (Ryzen 9800X3D, RTX 5070 + Radeon iGPU, NVMe), kernel 7.1.8-3

    12.171 s firmware + 3.097 s loader + 3.933 s kernel + 2.464 s userspace = 21.666 s

- **firmware:** the motherboard before Limine. BIOS fast-boot settings, not Idua.
- **loader:** includes the time the Limine menu waited (timeout 7 s).
- **userspace, open lead:** `boot.mount` (the EFI partition, `x-systemd.automount`
  in fstab) finished at 2.431 s although its disk was there at 0.855 s,
  and the boot ended right after it. Same pattern as binfmt_misc: something
  touches `/boot` early and waits for the automount. Find out what
  (`systemd-analyze critical-chain boot.mount`, debug log), then mount the
  EFI partition differently or drop that access.
- **kernel, open lead:** 3.9 s against 0.3 s in QEMU: hardware init (GPUs,
  firmware loading, NVMe). Look at `dmesg` timestamps and
  `initcall_debug` to see which drivers take the time.

## Kernel

- Debugging that defconfig leaves on is off (`kernel/perf.config`):
  DEBUG_ENTRY, DEBUG_STACK_USAGE, X86_DEBUG_FPU, DEBUG_DEVRES.
- 1000 Hz, full preemption (`preempt=lazy` on the command line to compare).
- CPU mitigations stay on (a security trade-off, not a default to change).
- Later: sched_ext (needs pahole for BTF), a scheduler patch like BORE,
  measured against this baseline.
