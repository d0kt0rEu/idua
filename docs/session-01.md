# Session 1: Arch host ready, LFS chapters 2–4, first SBU

Goal: finish with chapters 2–4 done and Binutils pass 1 (chapter 5.2) timed.
About 3 hours. Book: [LFS 13.1-systemd](https://www.linuxfromscratch.org/lfs/view/13.1-systemd/).

Rule for this session: anything that touches a disk (`cfdisk`, `mkfs`), you read back to Claude before pressing Enter.

---

## 0. Connect Claude (done)
- [x] Chat open in the desktop app, home folder connected.

## 1. Windows: free the space (20–30 min)
Your shell history shows you already started this from Arch (`ntfsresize -n -s 1798G /dev/nvme0n1p2`, then GParted).
Check where it got to first:

```bash
lsblk -o NAME,SIZE,MODEL,FSTYPE,LABEL,PARTTYPENAME
```

- [x] **Done 2026-12-02:** 200 GB carved out, Windows C: is now 1.6 TB.
- [ ] If the ~200 GB is already unallocated (or an empty partition) and Windows has booted fine once since: skip to step 2.
- [ ] Otherwise, the Windows-side route: back up, save the BitLocker key off the PC and suspend BitLocker,
      Fast Startup off, `powercfg /h off`, `chkdsk C: /f`, reboot, then Disk Management → Shrink C: by 200 GB.
      Leave it **unallocated**. Boot Windows once to check.

> Don't resize NTFS from Linux if BitLocker is on: `ntfsresize` can't see inside an encrypted volume.

## 2. Arch: get the host ready (20 min)
```bash
sudo pacman -Syu
sudo pacman -S --needed base-devel texinfo python perl wget zstd dosfstools
chmod +x ~/idua/scripts/*.sh      # file copies from Claude arrive without the exec bit
~/idua/scripts/host-check.sh
```
- [x] Every line in part 1 says OK (paste any ERROR to Claude).
- [x] Note the ESP mount point, size and free space from part 3 in `docs/build-log.md`.
- [ ] Back up Arch's ESP and `limine.conf` (Claude will give the exact command once we see part 3).

## 3. Format the partition from Arch (15 min)
```bash
lsblk -o NAME,SIZE,MODEL,FSTYPE      # find the ~200 GB space on the Windows NVMe
sudo cfdisk /dev/<windows drive>     # e.g. /dev/nvme0n1 – read it back to Claude first
```
- [x] **Done 2026-12-02:** `nvme1n1p6`, 200 GB, type Linux filesystem, ext4, LABEL=idua. Skip this step.
- [ ] In cfdisk: on the free space choose **New** (all of it), or select the empty partition Windows made.
      **Type** → `Linux filesystem`, then **Write**, type `yes`. (A Windows "Basic data" type would let Windows offer to format it.)
- [ ] Format it, with the label the scripts look for. Read it back to Claude first:
```bash
sudo mkfs.ext4 -L idua /dev/<that partition>
```

## 4. LFS chapters 2.6–4 (60–90 min)
```bash
source ~/idua/scripts/lfs-env.sh                       # 2.6: LFS=/mnt/lfs, umask 022
sudo ~/idua/scripts/mount-lfs.sh                       # 2.7: mounts LABEL=idua at /mnt/lfs
sudo LFS=/mnt/lfs ~/idua/scripts/ch3-sources.sh        # 3: download + md5 check (~500 MB)
sudo LFS=/mnt/lfs ~/idua/scripts/ch4-setup.sh          # 4.2–4.4: layout, lfs user, environment
sudo passwd lfs
sudo LFS=/mnt/lfs ~/idua/scripts/backup-lfs.sh ch4     # first tarball backup
```
- [x] Read each script before running it; they're short and commented. Ask about any line.
- [x] `su - lfs`, then `echo $LFS $LFS_TGT $MAKEFLAGS` shows `/mnt/lfs x86_64-lfs-linux-gnu -j16`.

## 5. The idua repo (15 min)
The folder already exists at `~/idua` (Claude made the skeleton). Turn it into the GitHub repo:
```bash
cd ~/idua
git init -b main
git add .
git commit -m "Idua: repo skeleton and LFS session-1 scripts"
gh repo create idua --public --source . --push
```
- [x] Repo is up at `github.com/d0kt0rEu/idua`.
- [ ] From now on every command goes into `docs/build-log.md` with a note on why.

## 6. Stop point: measure 1 SBU (10 min + the build)
As the lfs user, by hand, exactly as the book's [5.2 Binutils pass 1](https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter05/binutils-pass1.html):

```bash
su - lfs
cd $LFS/sources
tar -xf binutils-2.47.tar.xz
cd binutils-2.47
mkdir -v build && cd build
time { ../configure --prefix=$LFS/tools \
             --with-sysroot=$LFS \
             --target=$LFS_TGT   \
             --disable-nls       \
             --enable-gprofng=no \
             --disable-werror    \
             --enable-new-dtags  \
             --enable-default-hash-style=gnu && make && make install; }
cd $LFS/sources && rm -rf binutils-2.47
```
- [x] The `real` time is **1 SBU** (21.1 s). Write it in the build log. Every other package's time in the book is a multiple of it.

## Remember for later
- Limine, not GRUB (chapter 10 is replaced). Idua's kernel goes in its own folder on Arch's ESP plus a `limine.conf` entry.
- Chapter 8 installs go through `DESTDIR` + `pwpm -b`, so `pwpm -b` has to exist before chapter 8.
- After chapter 7: `sudo mv /etc/bash.bashrc.NOUSE /etc/bash.bashrc`.
