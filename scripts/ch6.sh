#!/bin/bash
# LFS 13.1-systemd chapter 6: cross-compiling the temporary tools.
# Every package's commands are the book's, word for word:
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter06/
# The script only adds: unpacking, timing, one log per package, cleanup,
# and stopping at the first error.
#
# Run it as the lfs user. lfs can't read your home folder, so copy it first:
#   sudo install -m 755 ~/idua/scripts/ch6.sh /mnt/lfs/sources/
#   su - lfs
#   $LFS/sources/ch6.sh
#
# Safe to run again after a failure: finished packages are skipped.
#   ONLY=gawk $LFS/sources/ch6.sh    rebuild just one package
#   REDO=1 $LFS/sources/ch6.sh       rebuild everything
set -uo pipefail
# The book writes --build=$(config.guess) unquoted; kept exactly as written.
# shellcheck disable=SC2046

SBU=21.1                          # your Binutils pass 1 time, in seconds
LOGS=$LFS/sources/ch6-logs        # one log per package, plus times.txt

# ---------- checks: the wrong user or environment can damage Arch ----------

[ "$(whoami)" = lfs ] || { echo "Run me as the lfs user (su - lfs)."; exit 1; }
[ "${LFS:-}" = /mnt/lfs ] || { echo "LFS is '${LFS:-}', expected /mnt/lfs. Use su - lfs."; exit 1; }
[ -n "${LFS_TGT:-}" ] || { echo "LFS_TGT is not set. Use su - lfs."; exit 1; }
mountpoint -q "$LFS" || { echo "$LFS is not mounted."; exit 1; }
command -v "$LFS_TGT-gcc" >/dev/null || { echo "$LFS_TGT-gcc not found: is chapter 5 done?"; exit 1; }
mkdir -p "$LOGS"

# ---------- the book's commands, one function per package ----------
# Each runs inside the unpacked source folder. 'set -e' (below) stops a
# function at its first failing command.

b_m4() {
    cat > $LFS/usr/share/config.site << EOF
ac_cv_func_posix_spawn_file_actions_addchdir=yes
ac_cv_func_posix_spawn_file_actions_addfchdir=yes
EOF
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_ncurses() {
    mkdir build
    pushd build
      ../configure --prefix=$LFS/tools AWK=gawk
      make -C include
      make -C progs tic
      install progs/tic $LFS/tools/bin
    popd
    ./configure --prefix=/usr                \
                --host=$LFS_TGT              \
                --build=$(./config.guess)    \
                --mandir=/usr/share/man      \
                --with-manpage-format=normal \
                --with-shared                \
                --without-normal             \
                --with-cxx-shared            \
                --without-debug              \
                --without-ada                \
                --disable-stripping          \
                AWK=gawk
    make
    make DESTDIR=$LFS install
    ln -sv libncursesw.so $LFS/usr/lib/libncurses.so
    sed -e 's/^#if.*XOPEN.*$/#if 1/' \
        -i $LFS/usr/include/curses.h
}

b_bash() {
    ./configure --prefix=/usr                      \
                --build=$(sh support/config.guess) \
                --host=$LFS_TGT                    \
                --without-bash-malloc              \
                --docdir=/usr/share/doc/bash-5.3
    make
    make DESTDIR=$LFS install
    ln -sv bash $LFS/bin/sh
}

b_coreutils() {
    ./configure --prefix=/usr                     \
                --host=$LFS_TGT                   \
                --build=$(build-aux/config.guess) \
                --enable-install-program=hostname
    make
    make DESTDIR=$LFS install
    mv -v $LFS/usr/bin/chroot              $LFS/usr/sbin
    mkdir -pv $LFS/usr/share/man/man8
    mv -v $LFS/usr/share/man/man1/chroot.1 $LFS/usr/share/man/man8/chroot.8
    sed -i 's/"1"/"8"/'                    $LFS/usr/share/man/man8/chroot.8
}

b_diffutils() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                gl_cv_func_strcasecmp_works=yes \
                --build=$(./build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_file() {
    mkdir build
    pushd build
      ../configure --disable-bzlib      \
                   --disable-libseccomp \
                   --disable-xzlib      \
                   --disable-zlib
      make
    popd
    ./configure --prefix=/usr --host=$LFS_TGT --build=$(./config.guess)
    make FILE_COMPILE=$(pwd)/build/src/file
    make DESTDIR=$LFS install
    rm -v $LFS/usr/lib/libmagic.la
}

b_findutils() {
    ./configure --prefix=/usr                   \
                --localstatedir=/var/lib/locate \
                --host=$LFS_TGT                 \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_gawk() {
    sed -i 's/extras//' Makefile.in
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_grep() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(./build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_gzip() {
    ./configure --prefix=/usr --host=$LFS_TGT
    make
    make DESTDIR=$LFS install
}

b_make() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_patch() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_sed() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(./build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_tar() {
    ./configure --prefix=/usr   \
                --host=$LFS_TGT \
                --build=$(build-aux/config.guess)
    make
    make DESTDIR=$LFS install
}

b_xz() {
    ./configure --prefix=/usr                     \
                --host=$LFS_TGT                   \
                --build=$(build-aux/config.guess) \
                --disable-static                  \
                --docdir=/usr/share/doc/xz-5.8.3
    make
    make DESTDIR=$LFS install
    rm -v $LFS/usr/lib/liblzma.la
}

b_binutils() {
    sed '6031s/$add_dir//' -i ltmain.sh
    mkdir -v build
    cd       build
    ../configure                   \
        --prefix=/usr              \
        --build=$(../config.guess) \
        --host=$LFS_TGT            \
        --disable-nls              \
        --enable-shared            \
        --enable-gprofng=no        \
        --disable-werror           \
        --enable-64-bit-bfd        \
        --enable-new-dtags         \
        --enable-default-hash-style=gnu
    make
    make DESTDIR=$LFS install
    rm -v $LFS/usr/lib/lib{bfd,ctf,ctf-nobfd,opcodes,sframe}.{a,la}
}

b_gcc() {
    tar -xf ../mpfr-4.2.2.tar.xz
    mv -v mpfr-4.2.2 mpfr
    tar -xf ../gmp-6.3.0.tar.xz
    mv -v gmp-6.3.0 gmp
    tar -xf ../mpc-1.4.1.tar.xz
    mv -v mpc-1.4.1 mpc
    case $(uname -m) in
      x86_64)
        sed -e '/m64=/s/lib64/lib/' \
            -i.orig gcc/config/i386/t-linux64
      ;;
    esac
    mkdir -v build
    cd       build
    ../configure                   \
        --build=$(../config.guess) \
        --host=$LFS_TGT            \
        --target=$LFS_TGT          \
        --prefix=/usr              \
        --with-build-sysroot=$LFS  \
        --enable-default-pie       \
        --enable-default-ssp       \
        --disable-fixincludes      \
        --disable-nls              \
        --disable-multilib         \
        --disable-libatomic        \
        --disable-libgomp          \
        --disable-libquadmath      \
        --disable-libsanitizer     \
        --disable-libssp           \
        --disable-libvtv           \
        --enable-languages=c,c++   \
        CXX_FOR_TARGET="$LFS_TGT-gcc -nostdinc++" \
        LDFLAGS_FOR_TARGET=-L$PWD/$LFS_TGT/libgcc \
        target_configargs=gcc_cv_target_thread_file=posix
    make
    make DESTDIR=$LFS install
    ln -sv gcc $LFS/usr/bin/cc
}

# ---------- the build order: section, folder name, function, book SBU ----------

PACKAGES=(
    "6.2  m4-1.4.21       b_m4        0.1"
    "6.3  ncurses-6.6     b_ncurses   0.4"
    "6.4  bash-5.3        b_bash      0.2"
    "6.5  coreutils-9.11  b_coreutils 0.3"
    "6.6  diffutils-3.12  b_diffutils 0.1"
    "6.7  file-5.48       b_file      0.1"
    "6.8  findutils-4.11.0 b_findutils 0.2"
    "6.9  gawk-5.4.1      b_gawk      0.1"
    "6.10 grep-3.12       b_grep      0.1"
    "6.11 gzip-1.14       b_gzip      0.1"
    "6.12 make-4.4.1      b_make      0.1"
    "6.13 patch-2.8       b_patch     0.1"
    "6.14 sed-4.10        b_sed       0.1"
    "6.15 tar-1.35        b_tar       0.1"
    "6.16 xz-5.8.3        b_xz        0.1"
    "6.17 binutils-2.47   b_binutils  0.4"
    "6.18 gcc-16.2.0      b_gcc       5.2"
)

# ---------- the machinery ----------

# build <section> <folder> <function> <book SBU>
build() {
    local sec=$1 dir=$2 fn=$3 book=$4
    local log=$LOGS/$dir.log done=$LOGS/$dir.done
    local name=${dir%-*}

    if [ -n "${ONLY:-}" ] && [ "$ONLY" != "$name" ]; then return 0; fi
    if [ -e "$done" ] && [ -z "${ONLY:-}" ] && [ -z "${REDO:-}" ]; then
        printf '  %-5s %-17s already built, skipping\n' "$sec" "$dir"
        return 0
    fi

    # Exactly one tarball must match, whatever its extension.
    local tarballs=("$LFS/sources/$dir".tar.*)
    if [ ! -e "${tarballs[0]}" ] || [ ${#tarballs[@]} -ne 1 ]; then
        echo "✗ $sec $dir: expected one $dir.tar.* in $LFS/sources, found: ${tarballs[*]}"
        exit 1
    fi

    printf '▸ %-5s %-17s building...' "$sec" "$dir"
    cd "$LFS/sources"
    rm -rf "$dir"
    local start=$EPOCHREALTIME
    # The whole build runs in a subshell with -e: the first failing command
    # stops it, and nothing leaks into the next package.
    (
        set -e
        tar -xf "${tarballs[0]}"
        cd "$dir"
        "$fn"
    ) > "$log" 2>&1
    local status=$?
    local secs
    secs=$(awk -v a="$start" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }')
    local sbu
    sbu=$(awk -v s="$secs" -v u="$SBU" 'BEGIN { printf "%.1f", s / u }')

    if [ $status -ne 0 ]; then
        printf '\r\033[K✗ %-5s %-17s FAILED after %ss\n\n' "$sec" "$dir" "$secs"
        echo "Last lines of $log:"
        tail -n 25 "$log"
        echo
        echo "The unpacked source is still in $LFS/sources/$dir. Send Claude the lines above."
        echo "Run the script again to retry; finished packages are skipped."
        exit 1
    fi

    cd "$LFS/sources"
    rm -rf "$dir"
    touch "$done"
    printf '\r\033[K✓ %-5s %-17s %6ss  %4s SBU  (book %s)\n' "$sec" "$dir" "$secs" "$sbu" "$book"
    printf '%s %s %s %s %s\n' "$sec" "$dir" "$secs" "$sbu" "$book" >> "$LOGS/times.txt"
}

echo "LFS chapter 6 as $(whoami): LFS=$LFS LFS_TGT=$LFS_TGT MAKEFLAGS=${MAKEFLAGS:-}"
echo "Logs: $LOGS"
echo
for p in "${PACKAGES[@]}"; do
    # shellcheck disable=SC2086
    build $p
done
echo
echo "Chapter 6 done. Times are in $LOGS/times.txt"
