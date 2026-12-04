#!/bin/bash
# LFS 13.1-systemd chapter 8, run INSIDE the chroot, as root.
#   https://www.linuxfromscratch.org/lfs/view/13.1-systemd/chapter08/
#
#   sudo ~/idua/scripts/chroot-enter.sh     (on Arch: enters the chroot)
#   /sources/ch8.sh                         (inside the chroot)
#
# The book's commands, changed in one way only: instead of installing straight
# into /, every package installs into its own folder ($PKG), gets packed with
# pwpm -b and installed with pwpm -i. So pwpm knows every file from the start.
#   make install            ->  make DESTDIR=$PKG install
#   edits to installed files ->  the same edits, in $PKG
#   files the book puts in /etc -> into $PKG/etc; pwpm ships them in
#     usr/share/factory/etc and creates them in /etc on install
# Generated data (locales, ld.so.cache, /etc/localtime) stays outside
# packages, made after install, like on Arch.
#
# Tests run only for the critical toolchain (glibc, binutils, gmp, mpfr, gcc).
# Their logs go next to the build logs; failures are counted, not fatal,
# because the book expects a few.
#
# Safe to run again: finished packages are skipped. ONLY=zlib rebuilds one.
# The book's commands are kept word for word, unquoted $(...) included:
# shellcheck disable=SC2046
set -uo pipefail

SBU=21.1
LOGS=/sources/ch8-logs
PKGS=/sources/packages          # the .pkg.tar.zst files
STAGE=/sources/pkg              # $PKG folders, one per package while it builds
TZ_ZONE=Europe/Warsaw           # for /etc/localtime

# ---------- are we really inside the chroot? (see ch7.sh) ----------
inside=no
if root1=$(stat -c %d:%i /proc/1/root/. 2>/dev/null); then
    [ "$(stat -c %d:%i /)" != "$root1" ] && inside=yes
elif [ -d /sources/ch6-logs ] && [ ! -e /mnt/lfs/sources ]; then
    inside=yes
fi
if [ "$inside" != yes ] || [ ! -d /sources/ch7-logs ]; then
    echo "Refusing to run: this is not the LFS chroot (or chapter 7 isn't done)."
    exit 1
fi
[ "$(id -u)" -eq 0 ] || { echo "Run me as root inside the chroot."; exit 1; }
command -v pwpm >/dev/null || { echo "pwpm is missing: re-enter with chroot-enter.sh, which copies it in."; exit 1; }
mkdir -p "$LOGS" "$PKGS" "$STAGE"

# ---------- helpers the package functions use ----------

# tests <command...>: run a test suite, log it separately, never stop the build
tests() {
    echo "running tests: $*" >&2
    "$@" > "$TESTLOG" 2>&1 || true
    echo "tests done, log: $TESTLOG" >&2
}

# slim <root>: the book's stripping (8.84) and its .la cleanup (8.85), done
# to a package folder before it's packed, the way Arch's makepkg strips. So
# pwpm's records always match the files on disk. Prints how many files it
# changed. NOSTRIP=1 keeps the debug symbols (.la files still go).
slim() {
    local root=$1 n=0 f b own mode
    while IFS= read -r f; do
        rm -f "$f"
        n=$((n + 1))
    done < <(find "$root/usr/lib" "$root/usr/libexec" -name '*.la' 2>/dev/null)
    if [ -n "${NOSTRIP:-}" ]; then echo "$n"; return 0; fi
    # The book's list: every .so and .a in /usr/lib, every file in
    # /usr/{bin,sbin,libexec}. Only real ELF files and ar archives, so no
    # "file format not recognized" noise from scripts.
    while IFS= read -r f; do
        case $(head -c4 "$f" 2>/dev/null | tr -d '\0') in
            $'\177ELF'|'!<ar') ;;
            *) continue ;;
        esac
        # strip writes a new file; keep owner and mode (setuid!) as they were
        own=$(stat -c %u:%g "$f")
        mode=$(stat -c %a "$f")
        b=${f##*/}
        case $b in
            # The book keeps these libraries' debug symbols in a .dbg file
            # next to them (gdb and valgrind need them). Same here, in the package.
            ld-linux-x86-64.so.2|libc.so.6|libthread_db.so.1|libquadmath.so.[0-9]*|\
            libstdc++.so.[0-9]*|libitm.so.[0-9]*|libatomic.so.[0-9]*)
                if [ ! -e "$f.dbg" ]; then
                    (cd "${f%/*}" &&
                     objcopy --only-keep-debug --compress-debug-sections=zstd "$b" "$b.dbg" &&
                     strip --strip-unneeded "$b" &&
                     objcopy --add-gnu-debuglink="$b.dbg" "$b") >&2 ||
                        echo "slim: couldn't split debug symbols of $f, left as it was" >&2
                fi
                ;;
            *)
                strip --strip-unneeded "$f" >&2 || echo "slim: couldn't strip $f, left as it was" >&2
                ;;
        esac
        chown "$own" "$f"
        chmod "$mode" "$f"
        n=$((n + 1))
    done < <(find "$root/usr/lib" -type f \( -name '*.so*' -o -name '*.a' \) ! -name '*.dbg' 2>/dev/null
             find "$root/usr/bin" "$root/usr/sbin" "$root/usr/libexec" -type f 2>/dev/null)
    echo "$n"
}

# pack <name> <version>: turn $PKG into a package and install it with pwpm.
# The release is 1, or $PKGREL (a rebuild of the same version: 7.1.8-2).
# Recipes (install-recipe.sh) also pass $PKGLICENSE and $PKGDEPENDS (the
# inside of a TOML list: "openssl", "zlib"), and NOSTRIP=1 where needed.
pack() {
    local name=$1 ver=$2 d f
    # Merged /usr: /bin, /sbin and /lib are symlinks into /usr on this system,
    # so files a package puts there really belong under usr/.
    for d in bin sbin lib; do
        if [ -d "$PKG/$d" ] && [ ! -L "$PKG/$d" ]; then
            mkdir -p "$PKG/usr/$d"
            cp -a "$PKG/$d/." "$PKG/usr/$d/"
            rm -rf "${PKG:?}/$d"
        fi
    done
    # The info index is shared by every package with an info manual, so no
    # package ships it; install-info adds this package's manuals after install.
    rm -f "$PKG/usr/share/info/dir"
    local infos=()
    while IFS= read -r f; do
        infos+=("/usr/share/info/${f##*/}")
    done < <(find "$PKG/usr/share/info" -maxdepth 1 -name '*.info' 2>/dev/null | sort)
    # /lib64 only ever holds the loader symlinks the system already has (ch5).
    if [ -d "$PKG/lib64" ]; then
        echo "dropping lib64/ (the system's own loader links): $(ls "$PKG/lib64")"
        rm -rf "${PKG:?}/lib64"
    fi
    local slimmed
    slimmed=$(slim "$PKG")
    echo "slim: stripped or dropped $slimmed files"
    # Some packages (systemd) ship their own usr/share/factory/etc. A file
    # there that another package already ships (glibc's nsswitch.conf) stays
    # with that package and is dropped from this one.
    local owner
    while IFS= read -r f; do
        owner=$(pwpm -o "/${f#"$PKG"/}" 2>/dev/null | sed -n 's/.* is owned by //p') || true
        if [ -n "$owner" ] && [ "$owner" != "$name" ]; then
            echo "dropping /${f#"$PKG"/}: $owner already ships it"
            rm -f "$f"
        fi
    done < <(find "$PKG/usr/share/factory" -type f 2>/dev/null)
    # /etc -> usr/share/factory/etc, each file declared as config.
    # pwpm ships only plain files there, so symlinks and empty folders in
    # /etc are noted here and made on the live system after install
    # (untracked, like the links systemctl makes).
    local configs=() setuids=() etclinks=() etcdirs=() owners=()
    if [ -d "$PKG/etc" ]; then
        while IFS= read -r f; do
            etclinks+=("${f#"$PKG"}"$'\t'"$(readlink "$f")")
            rm -f "$f"
        done < <(find "$PKG/etc" -type l | sort)
        while IFS= read -r f; do
            etcdirs+=("${f#"$PKG"}"$'\t'"$(stat -c %a "$f")")
        done < <(find "$PKG/etc" -type d -empty | sort)
        find "$PKG/etc" -mindepth 1 -depth -type d -empty -delete
        if [ -n "$(find "$PKG/etc" ! -type f ! -type d)" ]; then
            echo "$PKG/etc has something other than files and folders:"; find "$PKG/etc" ! -type f ! -type d
            return 1
        fi
        mkdir -p "$PKG/usr/share/factory/etc"
        while IFS= read -r f; do
            if [ -e "$PKG/usr/share/factory/etc/$f" ]; then
                echo "both etc/ and usr/share/factory/etc/ have $f"
                return 1
            fi
        done < <(cd "$PKG/etc" && find . -type f | sed 's|^\./||')
        cp -a "$PKG/etc/." "$PKG/usr/share/factory/etc/"
        rm -rf "${PKG:?}/etc"
    fi
    if [ -d "$PKG/usr/share/factory/etc" ]; then
        while IFS= read -r f; do
            configs+=("\"etc/${f#"$PKG"/usr/share/factory/etc/}\"")
        done < <(find "$PKG/usr/share/factory/etc" -type f | sort)
    fi
    # Empty folders outside usr/ (an empty var/ from --localstatedir, say)
    # carry nothing, so they go. Anything with files in it still needs a
    # decision in the package's function.
    for d in "$PKG"/*; do
        [ -d "$d" ] && [ "$(basename "$d")" != usr ] && find "$d" -depth -type d -empty -delete
    done
    for d in "$PKG"/*; do
        [ -e "$d" ] || continue
        [ "$(basename "$d")" = usr ] || { echo "unexpected top-level folder in the package: $d"; return 1; }
    done
    # pwpm records every file as root:root (for now). Note the files the
    # build gave another owner or group (dbus's launch helper, util-linux's
    # wall), and set them again on the live system after install.
    while IFS= read -r f; do
        owners+=("$f")
    done < <(find "$PKG/usr" ! -type l \( ! -uid 0 -o ! -gid 0 \) -printf '%U:%G\t%m\t/%P\n' | sed 's|\t/|\t/usr/|' | sort -t$'\t' -k3)
    # setuid/setgid files the book's build made: declare them.
    while IFS= read -r f; do
        setuids+=("\"${f#"$PKG"/}\"")
    done < <(find "$PKG/usr" -type f -perm /6000 | sort)

    mkdir -p "$PKG/.pwpm"
    # The steps that finish an install on the live system go into the
    # package as .pwpm/install.sh, which pwpm runs after every install and
    # upgrade: here in the chroot, and on any Idua installing it from the
    # repo. Each step is safe to run again.
    local e path rest script=$PKG/.pwpm/install.sh
    rm -f "$script"
    {
        for e in "${etcdirs[@]}"; do
            path=${e%%$'\t'*}
            printf '[ -d %q ] || install -d -m %s %q\n' "$path" "${e#*$'\t'}" "$path"
        done
        for e in "${etclinks[@]}"; do
            path=${e%%$'\t'*}
            printf 'mkdir -p %q\n' "$(dirname "$path")"
            printf '[ -e %q ] || [ -L %q ] || ln -s %q %q\n' "$path" "$path" "${e#*$'\t'}" "$path"
        done
        for e in "${owners[@]}"; do
            # owner \t mode \t path; chown clears setuid bits, so chmod after it
            path=${e##*$'\t'}
            rest=${e%$'\t'*}
            printf 'chown %q %q\n' "${rest%%$'\t'*}" "$path"
            printf 'chmod %s %q\n' "${rest#*$'\t'}" "$path"
        done
        if [ -n "$(find "$PKG/usr/lib" -name '*.so*' -print -quit 2>/dev/null)" ]; then
            echo "ldconfig"
        fi
        for f in "${infos[@]}"; do
            printf 'install-info %q /usr/share/info/dir || true\n' "$f"
        done
        # A recipe's post_install() (install-recipe.sh hands it over)
        if [ -n "${PKGSCRIPT:-}" ]; then cat "$PKGSCRIPT"; fi
    } > "$script.body"
    if [ -s "$script.body" ]; then
        {
            echo "# $name: what finishes installing it (pwpm runs this after every"
            echo "# install and upgrade, inside the system it installs into)."
            echo "set -e"
            cat "$script.body"
        } > "$script"
    fi
    rm -f "$script.body"
    {
        echo "format = 1"
        echo
        echo "[package]"
        echo "name    = \"$name\""
        echo "version = \"$ver\""
        echo "release = ${PKGREL:-1}"
        echo "arch    = \"x86_64\""
        echo "system  = ${PKGSYSTEM:-true}"
        echo "license = \"${PKGLICENSE:-unknown}\""
        echo
        if [ -n "${PKGDEPENDS:-}" ]; then
            echo "[depends]"
            echo "runtime = [$PKGDEPENDS]"
            echo
        fi
        echo "[meta]"
        echo "files = \"files.tsv\""
        if [ -f "$script" ]; then echo "script = \"install.sh\""; fi
        if [ ${#configs[@]} -gt 0 ] || [ ${#setuids[@]} -gt 0 ]; then
            echo
            echo "[install]"
            [ ${#configs[@]} -gt 0 ] && echo "config = [$(IFS=,; echo "${configs[*]}")]"
            [ ${#setuids[@]} -gt 0 ] && echo "setuid = [$(IFS=,; echo "${setuids[*]}")]"
        fi
    } > "$PKG/.pwpm/pkg.def"

    (cd "$PKGS" && pwpm -b "$PKG/.pwpm/pkg.def")
    # pwpm runs .pwpm/install.sh itself, right after installing
    pwpm -i "$PKGS/$name-$ver-${PKGREL:-1}-x86_64.pkg.tar.zst" --overwrite
    rm -rf "${PKG:?}"
}

# One-time repair: batch 1's glibc package still contains the info index.
# Take it out of the saved package, repack, reinstall (pwpm then removes the
# old file from the system), and rebuild the index from every manual.
repair_infodir() (
    # ( ) instead of { }: this runs in a subshell with set -e, so any failing
    # step stops the repair instead of carrying on.
    set -e
    local owner ver arc fix f
    # No owner (the normal case after the repair): nothing to do.
    owner=$(pwpm -o /usr/share/info/dir 2>/dev/null | sed -n 's/.* is owned by //p') || true
    [ -n "$owner" ] || exit 0
    ver=$(pwpm -l | awk -v n="$owner" '$1 == n { print $2 }')
    arc=$PKGS/$owner-$ver-x86_64.pkg.tar.zst
    echo "repairing $owner: taking usr/share/info/dir out of its package"
    fix=$STAGE/repair-$owner
    rm -rf "$fix"
    mkdir -p "$fix"
    tar --zstd -xpf "$arc" -C "$fix"
    rm -f "$fix/.pwpm/files.tsv" "$fix/usr/share/info/dir"
    (cd "$PKGS" && pwpm -b "$fix/.pwpm/pkg.def" --progress bars)
    pwpm -i "$arc" --progress bars
    rm -rf "$fix"
    for f in /usr/share/info/*.info; do
        install-info "$f" /usr/share/info/dir || true
    done
    if pwpm -o /usr/share/info/dir >/dev/null 2>&1; then
        echo "the repair didn't work: /usr/share/info/dir still has an owner"
        exit 1
    fi
    echo "repaired: /usr/share/info/dir is now shared, owned by no package"
)

# ---------- the packages ----------

b_manpages() {
    rm -v man3/crypt*
    make -R GIT=false prefix=/usr DESTDIR=$PKG install
    pack man-pages 6.18
}

b_ianaetc() {
    mkdir -p $PKG/etc
    cp -v services protocols $PKG/etc
    pack iana-etc 20260805
}

b_glibc() {
    patch -Np1 -i ../glibc-fhs-1.patch
    patch -Np1 -i ../glibc-2.44-upstream_fixes-1.patch
    mkdir -v build
    cd       build
    ../configure --prefix=/usr                   \
                 --disable-werror                \
                 --disable-nscd                  \
                 libc_cv_slibdir=/usr/lib        \
                 --enable-stack-protector=strong \
                 --enable-kernel=5.10
    make
    tests make check
    # The book: touch /etc/ld.so.conf before installing. Here it goes in the
    # package, with the book's contents (section 8.5.2.3), since the install
    # step runs ldconfig against $PKG.
    mkdir -p $PKG/etc
    cat > $PKG/etc/ld.so.conf << "EOF"
# Begin /etc/ld.so.conf
/usr/local/lib
/opt/lib

EOF
    cat >> $PKG/etc/ld.so.conf << "EOF"
# Add an include directory
include /etc/ld.so.conf.d/*.conf

EOF
    sed '/test-installation/s@$(PERL)@echo not running@' -i ../Makefile
    make DESTDIR=$PKG install
    sed '/RTLDLIST=/s@/usr@@g' -i $PKG/usr/bin/ldd
    cat > $PKG/etc/nsswitch.conf << "EOF"
# Begin /etc/nsswitch.conf

passwd: files systemd
group: files systemd
shadow: files systemd

hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
networks: files

protocols: files
services: files
ethers: files
rpc: files

# End /etc/nsswitch.conf
EOF
    # Generated, not shipped: the loader cache (ldconfig makes it after install)
    # and glibc's /var/db/Makefile (for nss_db, which LFS doesn't use).
    rm -fv $PKG/etc/ld.so.cache
    rm -rf "${PKG:?}"/var
    pack glibc 2.44

    # After install, on the live system: the book's locales and the include folder.
    mkdir -pv /etc/ld.so.conf.d
    localedef -i C -f UTF-8 C.UTF-8
    localedef -i cs_CZ -f UTF-8 cs_CZ.UTF-8
    localedef -i de_DE -f ISO-8859-1 de_DE
    localedef -i de_DE@euro -f ISO-8859-15 de_DE@euro
    localedef -i de_DE -f UTF-8 de_DE.UTF-8
    localedef -i el_GR -f ISO-8859-7 el_GR
    localedef -i en_GB -f ISO-8859-1 en_GB
    localedef -i en_GB -f UTF-8 en_GB.UTF-8
    localedef -i en_HK -f ISO-8859-1 en_HK
    localedef -i en_PH -f ISO-8859-1 en_PH
    localedef -i en_US -f ISO-8859-1 en_US
    localedef -i en_US -f UTF-8 en_US.UTF-8
    localedef -i es_ES -f ISO-8859-15 es_ES@euro
    localedef -i es_MX -f ISO-8859-1 es_MX
    localedef -i fa_IR -f UTF-8 fa_IR
    localedef -i fr_FR -f ISO-8859-1 fr_FR
    localedef -i fr_FR@euro -f ISO-8859-15 fr_FR@euro
    localedef -i fr_FR -f UTF-8 fr_FR.UTF-8
    localedef -i is_IS -f ISO-8859-1 is_IS
    localedef -i is_IS -f UTF-8 is_IS.UTF-8
    localedef -i it_IT -f ISO-8859-1 it_IT
    localedef -i it_IT -f ISO-8859-15 it_IT@euro
    localedef -i it_IT -f UTF-8 it_IT.UTF-8
    localedef -i ja_JP -f EUC-JP ja_JP
    localedef -i ja_JP -f UTF-8 ja_JP.UTF-8
    localedef -i nl_NL@euro -f ISO-8859-15 nl_NL@euro
    localedef -i ru_RU -f KOI8-R ru_RU.KOI8-R
    localedef -i ru_RU -f UTF-8 ru_RU.UTF-8
    localedef -i se_NO -f UTF-8 se_NO.UTF-8
    localedef -i ta_IN -f UTF-8 ta_IN.UTF-8
    localedef -i tr_TR -f UTF-8 tr_TR.UTF-8
    localedef -i zh_CN -f GB18030 zh_CN.GB18030
    localedef -i zh_HK -f BIG5-HKSCS zh_HK.BIG5-HKSCS
    localedef -i zh_TW -f UTF-8 zh_TW.UTF-8
    # Idua addition: Polish, for this machine.
    localedef -i pl_PL -f UTF-8 pl_PL.UTF-8
}

# Time zone data: the book installs it as part of glibc (8.5.2.2); here it's
# its own package, so it can be updated without rebuilding the C library.
b_tzdata() {
    ZONEINFO=$PKG/usr/share/zoneinfo
    mkdir -pv $ZONEINFO/{posix,right}

    for tz in etcetera southamerica northamerica europe africa antarctica  \
              asia australasia backward; do
        zic -L /dev/null   -d $ZONEINFO       ${tz}
        zic -L /dev/null   -d $ZONEINFO/posix ${tz}
        zic -L leapseconds -d $ZONEINFO/right ${tz}
    done

    cp -v zone.tab zone1970.tab iso3166.tab $ZONEINFO
    zic -d $ZONEINFO -p America/New_York
    unset ZONEINFO tz
    pack tzdata 2026c
    ln -sfv /usr/share/zoneinfo/$TZ_ZONE /etc/localtime
}

b_zlib() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    rm -fv $PKG/usr/lib/libz.a
    pack zlib 1.3.2
}

b_bzip2() {
    patch -Np1 -i ../bzip2-1.0.8-install_docs-1.patch
    sed -i 's@\(ln -s -f \)$(PREFIX)/bin/@\1@' Makefile
    sed -i "s@(PREFIX)/man@(PREFIX)/share/man@g" Makefile
    make -f Makefile-libbz2_so
    make clean
    make
    make PREFIX=$PKG/usr install
    cp -av libbz2.so.* $PKG/usr/lib
    ln -sfv libbz2.so.1.0.8 $PKG/usr/lib/libbz2.so
    ln -sfv libbz2.so.1.0.8 $PKG/usr/lib/libbz2.so.1
    cp -v bzip2-shared $PKG/usr/bin/bzip2
    for i in $PKG/usr/bin/{bzcat,bunzip2}; do
      ln -sfv bzip2 $i
    done
    rm -fv $PKG/usr/lib/libbz2.a
    pack bzip2 1.0.8
}

b_xz() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/xz-5.8.3
    make
    make DESTDIR=$PKG install
    pack xz 5.8.3
}

b_lz4() {
    make BUILD_STATIC=no PREFIX=/usr
    make BUILD_STATIC=no PREFIX=/usr DESTDIR=$PKG install
    pack lz4 1.10.0
}

b_zstd() {
    make prefix=/usr
    make prefix=/usr DESTDIR=$PKG install
    rm -v $PKG/usr/lib/libzstd.a
    pack zstd 1.5.7
}


# ================= batch 2: 8.11–8.32 =================

b_file() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack file 5.48
}

b_readline() {
    sed -i '/MV.*old/d' Makefile.in
    sed -i '/{OLDSUFF}/c:' support/shlib-install
    sed -i 's/-Wl,-rpath,[^ ]*//' support/shobj-conf
    sed -e '270a\
     else\
       chars_avail = 1;'      \
        -e '288i\   result = -1;' \
        -i.orig input.c
    ./configure --prefix=/usr    \
                --disable-static \
                --with-curses    \
                --docdir=/usr/share/doc/readline-8.3
    make SHLIB_LIBS="-lncursesw"
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/share/doc/readline-8.3
    install -v -m644 doc/*.{ps,pdf,html,dvi} $PKG/usr/share/doc/readline-8.3
    pack readline 8.3
}

b_pcre2() {
    ./configure --prefix=/usr                       \
                --docdir=/usr/share/doc/pcre2-10.47 \
                --enable-unicode                    \
                --enable-jit                        \
                --enable-pcre2-16                   \
                --enable-pcre2-32                   \
                --enable-pcre2grep-libz             \
                --enable-pcre2grep-libbz2           \
                --enable-pcre2test-libreadline      \
                --disable-static
    make
    make DESTDIR=$PKG install
    pack pcre2 10.47
}

b_m4() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack m4 1.4.21
}

b_bc() {
    CC='gcc -std=c99' ./configure --prefix=/usr -G -O3 -r
    make
    make DESTDIR=$PKG install
    pack bc 7.0.3
}

b_flex() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/flex-2.6.4
    make
    make DESTDIR=$PKG install
    ln -sv flex   $PKG/usr/bin/lex
    ln -sv flex.1 $PKG/usr/share/man/man1/lex.1
    pack flex 2.6.4
}

b_tcl() {
    SRCDIR=$(pwd)
    cd unix
    ./configure --prefix=/usr           \
                --mandir=/usr/share/man \
                --disable-rpath
    make

    sed -e "s|$SRCDIR/unix|/usr/lib|" \
        -e "s|$SRCDIR|/usr/include|"  \
        -i tclConfig.sh

    sed -e "s|$SRCDIR/unix/pkgs/tdbc1.1.13|/usr/lib/tdbc1.1.13|" \
        -e "s|$SRCDIR/pkgs/tdbc1.1.13/generic|/usr/include|"     \
        -e "s|$SRCDIR/pkgs/tdbc1.1.13/library|/usr/lib/tcl8.6|"  \
        -e "s|$SRCDIR/pkgs/tdbc1.1.13|/usr/include|"             \
        -i pkgs/tdbc1.1.13/tdbcConfig.sh

    sed -e "s|$SRCDIR/unix/pkgs/itcl4.3.7|/usr/lib/itcl4.3.7|" \
        -e "s|$SRCDIR/pkgs/itcl4.3.7/generic|/usr/include|"    \
        -e "s|$SRCDIR/pkgs/itcl4.3.7|/usr/include|"            \
        -i pkgs/itcl4.3.7/itclConfig.sh

    unset SRCDIR
    make DESTDIR=$PKG install
    chmod 644 $PKG/usr/lib/libtclstub8.6.a
    chmod -v u+w $PKG/usr/lib/libtcl8.6.so
    make DESTDIR=$PKG install-private-headers
    ln -sfv tclsh8.6 $PKG/usr/bin/tclsh
    mv -v $PKG/usr/share/man/man3/{Thread,Tcl_Thread}.3
    cd ..
    tar -xf ../tcl8.6.18-html.tar.gz --strip-components=1
    mkdir -v -p $PKG/usr/share/doc/tcl-8.6.18
    cp -v -r  ./html/* $PKG/usr/share/doc/tcl-8.6.18
    pack tcl 8.6.18
}

b_expect() {
    # The book's check that pseudo-terminals work in the chroot; must print "ok".
    python3 -c 'from pty import spawn; spawn(["echo", "ok"])'
    patch -Np1 -i ../expect-5.45.4-gcc15-1.patch
    ./configure --prefix=/usr           \
                --with-tcl=/usr/lib     \
                --enable-shared         \
                --disable-rpath         \
                --mandir=/usr/share/man \
                --with-tclinclude=/usr/include
    make
    make DESTDIR=$PKG install
    ln -svf expect5.45.4/libexpect5.45.4.so $PKG/usr/lib
    pack expect 5.45.4
}

b_dejagnu() {
    mkdir -v build
    cd       build
    ../configure --prefix=/usr
    makeinfo --html --no-split -o doc/dejagnu.html ../doc/dejagnu.texi
    makeinfo --plaintext       -o doc/dejagnu.txt  ../doc/dejagnu.texi
    make DESTDIR=$PKG install
    install -v -dm755  $PKG/usr/share/doc/dejagnu-1.6.3
    install -v -m644   doc/dejagnu.{html,txt} $PKG/usr/share/doc/dejagnu-1.6.3
    pack dejagnu 1.6.3
}

b_ninja() {
    # The book's patch so NINJAJOBS can limit ninja's jobs (not set here).
    sed -i '/int Guess/a \
  int   j = 0;\
  char* jobs = getenv( "NINJAJOBS" );\
  if ( jobs != NULL ) j = atoi( jobs );\
  if ( j > 0 ) return j;\
' src/ninja.cc
    python3 configure.py --bootstrap --verbose
    install -vDm755 ninja $PKG/usr/bin/ninja
    install -vDm644 misc/bash-completion $PKG/usr/share/bash-completion/completions/ninja
    install -vDm644 misc/zsh-completion  $PKG/usr/share/zsh/site-functions/_ninja
    pack ninja 1.13.2
}

# Idua fix, not in the book: the temporary Python from chapter 7 was built
# before zlib existed, so it has no zlib module, and meson (8.21) needs it.
# Rebuild it with the book's own chapter 7 commands (7.10) now that zlib is
# installed (8.6). Like all temporary tools it stays untracked; the final
# Python (8.54) replaces it through pwpm.
b_python_temp() {
    ./configure --prefix=/usr       \
                --enable-shared     \
                --without-ensurepip \
                --without-static-libpython
    make
    make install
    python3 -c 'import zlib; print("python3 now has zlib", zlib.ZLIB_VERSION)'
}

b_pkgconf() {
    tar -xf ../meson-1.12.0.tar.gz
    mkdir build
    cd    build
    python3 ../meson-1.12.0/meson.py setup --prefix=/usr --buildtype=release ..
    ninja
    DESTDIR=$PKG ninja install
    mv $PKG/usr/share/doc/pkgconf{,-3.0.5}
    ln -sv pkgconf   $PKG/usr/bin/pkg-config
    ln -sv pkgconf.1 $PKG/usr/share/man/man1/pkg-config.1
    pack pkgconf 3.0.5
}

b_binutils() {
    mkdir -v build
    cd       build
    ../configure --prefix=/usr       \
                 --sysconfdir=/etc   \
                 --enable-ld=default \
                 --enable-plugins    \
                 --enable-shared     \
                 --disable-werror    \
                 --enable-64-bit-bfd \
                 --enable-new-dtags  \
                 --with-system-zlib  \
                 --with-lib-path=/usr/lib \
                 --enable-default-hash-style=gnu
    make tooldir=/usr
    tests make -k check
    # The book's failure list, into the test log (one gprofng test is expected).
    grep '^FAIL:' $(find -name '*.log') >> "$TESTLOG" || true
    make tooldir=/usr DESTDIR=$PKG install
    rm -rfv $PKG/usr/lib/lib{bfd,ctf,ctf-nobfd,gprofng,opcodes,sframe}.a \
            $PKG/usr/share/doc/gprofng/
    pack binutils 2.47
}

b_gmp() {
    sed -i '/long long t1;/,+1s/()/(...)/' configure
    # Idua runs on any x86-64 CPU, so not the book's default (tuned to the
    # build machine's CPU, which can crash on an older one). As Arch does it:
    # --build with a plain CPU name stops configure picking this CPU's code,
    # and --enable-fat builds the code for every CPU into the library, which
    # picks the right one when it loads. Generic, and still as fast.
    ./configure --prefix=/usr    \
                --build=x86_64-pc-linux-gnu \
                --enable-fat     \
                --enable-cxx     \
                --disable-static \
                --docdir=/usr/share/doc/gmp-6.3.0
    make
    make html
    tests make check
    # The book: at least 199 tests must pass. Stop here if not.
    local passed
    passed=$(cat $(find -name '*.log') | grep -c ^PASS)
    echo "gmp: $passed tests passed (the book needs at least 199)" | tee -a "$TESTLOG"
    [ "$passed" -ge 199 ]
    make DESTDIR=$PKG install
    make DESTDIR=$PKG install-html
    PKGREL=2 pack gmp 6.3.0     # 2: rebuilt generic (1 was tuned to the build CPU)
}

b_mpfr() {
    ./configure --prefix=/usr        \
                --disable-static     \
                --enable-thread-safe \
                --docdir=/usr/share/doc/mpfr-4.2.2
    make
    make html
    tests make check
    make DESTDIR=$PKG install
    make DESTDIR=$PKG install-html
    pack mpfr 4.2.2
}

b_mpc() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/mpc-1.4.1
    make
    make html
    make DESTDIR=$PKG install
    make DESTDIR=$PKG install-html
    pack mpc 1.4.1
}

b_attr() {
    ./configure --prefix=/usr     \
                --disable-static  \
                --sysconfdir=/etc \
                --docdir=/usr/share/doc/attr-2.6.0
    make
    make DESTDIR=$PKG install
    pack attr 2.6.0
}

b_acl() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/acl-2.4.0
    make
    make DESTDIR=$PKG install
    pack acl 2.4.0
}

b_libcap() {
    sed -i '/install -m.*STA/d' libcap/Makefile
    make prefix=/usr lib=lib
    make prefix=/usr lib=lib DESTDIR=$PKG install
    pack libcap 2.78
}

b_libxcrypt() {
    sed -i '/strchr/s/const//' lib/crypt-{sm3,gost}-yescrypt.c
    ./configure --prefix=/usr                \
                --enable-hashes=strong,glibc \
                --enable-obsolete-api=no     \
                --disable-static             \
                --disable-failure-tokens
    make
    make DESTDIR=$PKG install
    pack libxcrypt 4.5.2
}

b_shadow() {
    find man -name Makefile.in -exec sed -i 's/getspnam\.3 / /' {} \;
    find man -name Makefile.in -exec sed -i 's/passwd\.5 / /'   {} \;
    sed -e 's:#ENCRYPT_METHOD SHA512:ENCRYPT_METHOD YESCRYPT:' \
        -e 's:/var/spool/mail:/var/mail:'                      \
        -e '/PATH=/{s@/sbin:@@;s@/bin:@@}'                     \
        -i etc/login.defs
    # The book: touch /usr/bin/passwd first, so install puts passwd in /usr/bin.
    touch /usr/bin/passwd
    mkdir -p $PKG/usr/bin
    touch $PKG/usr/bin/passwd
    ./configure --sysconfdir=/etc   \
                --disable-static    \
                --with-{b,yes}crypt \
                --without-libbsd    \
                --disable-logind    \
                --with-group-name-max-length=32
    make
    make exec_prefix=/usr DESTDIR=$PKG install
    make -C man DESTDIR=$PKG install-man
    pack shadow 4.20.2

    # After install, on the live system: these generate files from your users.
    pwconv
    grpconv
    mkdir -p /etc/default
    useradd -D --gid 999
    touch /etc/sub{u,g}id
}

b_gawk() {
    sed -i 's/extras//' Makefile.in
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    ln -sv gawk.1 $PKG/usr/share/man/man1/awk.1
    install -vDm644 doc/{awkforai.txt,*.{eps,pdf,jpg}} -t $PKG/usr/share/doc/gawk-5.4.1
    pack gawk 5.4.1
}

b_gcc() {
    case $(uname -m) in
      x86_64)
        sed -e '/m64=/s/lib64/lib/' \
            -i.orig gcc/config/i386/t-linux64
      ;;
    esac
    mkdir -v build
    cd       build
    ../configure --prefix=/usr            \
                 LD=ld                    \
                 --enable-languages=c,c++ \
                 --enable-default-pie     \
                 --enable-default-ssp     \
                 --enable-host-pie        \
                 --enable-targets=all     \
                 --disable-multilib       \
                 --disable-bootstrap      \
                 --disable-fixincludes    \
                 --with-system-zlib
    make
    ulimit -s -H unlimited
    chown -R tester .
    tests su tester -c "PATH=$PATH make -k check"
    ../contrib/test_summary -t | grep -A7 Summ >> "$TESTLOG" || true
    make DESTDIR=$PKG install

    # The book's links. It finds the paths with gcc -print-*-name, which
    # would ask the old compiler (chapter 6) here, so they're spelled out.
    local triplet=x86_64-pc-linux-gnu ver=16.2.0
    ln -svr $PKG/usr/bin/cpp $PKG/usr/lib
    ln -sv gcc $PKG/usr/bin/cc              # LFS makes it in chapter 6 (gcc pass 2)
    ln -sv gcc.1 $PKG/usr/share/man/man1/cc.1
    mkdir -pv $PKG/usr/lib/bfd-plugins
    ln -sfvr $PKG/usr/libexec/gcc/$triplet/$ver/liblto_plugin.so $PKG/usr/lib/bfd-plugins/
    mkdir -pv $PKG/usr/share/gdb/auto-load/usr/lib
    mv -v $PKG/usr/lib/*gdb.py $PKG/usr/share/gdb/auto-load/usr/lib
    pack gcc 16.2.0

    # The book's toolchain sanity checks, on the installed compiler. Each
    # grep must find its line; if one doesn't, the script stops here.
    cd /tmp
    echo 'int main(){}' | cc -x c - -v -Wl,--verbose &> dummy.log
    # (grep >/dev/null, not grep -q: -q stops reading early, and with
    #  pipefail the tee before it would then count as a failure)
    readelf -l a.out | grep ': /lib' | tee -a "$TESTLOG" | grep '/lib64/ld-linux-x86-64.so.2' >/dev/null
    grep -E -o '/usr/lib.*/S?crt[1in].*succeeded' dummy.log | tee -a "$TESTLOG" | grep -c succeeded | grep -x 3 >/dev/null
    grep "/lib.*/libc.so.6 " dummy.log | tee -a "$TESTLOG" | grep 'attempt to open /usr/lib/libc.so.6 succeeded' >/dev/null
    grep found dummy.log | tee -a "$TESTLOG" | grep 'found ld-linux-x86-64.so.2 at /usr/lib/ld-linux-x86-64.so.2' >/dev/null
    echo "gcc sanity checks: all as the book expects" | tee -a "$TESTLOG"
    rm -v a.out dummy.log
}


# ================= batch 3: 8.33–8.59 =================

b_ncurses() {
    ./configure --prefix=/usr           \
                --mandir=/usr/share/man \
                --with-shared           \
                --without-debug         \
                --without-normal        \
                --with-cxx-shared       \
                --enable-pc-files       \
                --with-pkg-config-libdir=/usr/lib/pkgconfig
    make
    # The book installs into dest/ and copies with cp --remove-destination,
    # so the running shell's libncursesw isn't overwritten in place. pwpm -i
    # already replaces files with rename(), which is safe in the same way.
    make DESTDIR=$PKG install
    sed -e 's/^#if.*XOPEN.*$/#if 1/' \
        -i $PKG/usr/include/curses.h
    for lib in ncurses form panel menu ; do
        ln -sfv lib${lib}w.so $PKG/usr/lib/lib${lib}.so
        ln -sfv ${lib}w.pc    $PKG/usr/lib/pkgconfig/${lib}.pc
    done
    ln -sfv libncursesw.so $PKG/usr/lib/libcurses.so
    mkdir -p $PKG/usr/share/doc
    cp -v -R doc -T $PKG/usr/share/doc/ncurses-6.6
    pack ncurses 6.6
}

b_sed() {
    ./configure --prefix=/usr
    make
    make html
    make DESTDIR=$PKG install
    install -vDm644 doc/sed.html -t $PKG/usr/share/doc/sed-4.10
    pack sed 4.10
}

b_psmisc() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack psmisc 23.7
}

b_gettext() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/gettext-1.0
    make
    make DESTDIR=$PKG install
    chmod -v 0755 $PKG/usr/lib/preloadable_libintl.so
    pack gettext 1.0
}

b_bison() {
    ./configure --prefix=/usr --docdir=/usr/share/doc/bison-3.8.2
    make
    make DESTDIR=$PKG install
    pack bison 3.8.2
}

b_grep() {
    sed -i "s/echo/#echo/" src/egrep.sh
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack grep 3.12
}

b_bash() {
    ./configure --prefix=/usr             \
                --without-bash-malloc     \
                --with-installed-readline \
                --docdir=/usr/share/doc/bash-5.3
    make
    make DESTDIR=$PKG install
    # Idua, not the book: the sh -> bash link (made by hand in chapter 6)
    # belongs to the bash package, like on Arch.
    ln -sv bash $PKG/usr/bin/sh
    pack bash 5.3
    # The book now runs exec /usr/bin/bash --login to switch to the new bash.
    # This script keeps going with the old one (pwpm swapped the file, the
    # running copy stays in memory); the next chroot-enter uses the new one.
}

b_libtool() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    rm -fv $PKG/usr/lib/libltdl.a
    pack libtool 2.6.2
}

b_gdbm() {
    ./configure --prefix=/usr    \
                --disable-static \
                --enable-libgdbm-compat
    make
    make DESTDIR=$PKG install
    pack gdbm 1.26
}

b_gperf() {
    ./configure --prefix=/usr --docdir=/usr/share/doc/gperf-3.3
    make
    make DESTDIR=$PKG install
    pack gperf 3.3
}

b_expat() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/expat-2.8.3
    make
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/share/doc/expat-2.8.3
    install -v -m644 doc/*.{html,css} $PKG/usr/share/doc/expat-2.8.3
    pack expat 2.8.3
}

b_inetutils() {
    sed -i 's/def HAVE_TERMCAP_TGETENT/ 1/' telnet/telnet.c
    ./configure --prefix=/usr        \
                --bindir=/usr/bin    \
                --localstatedir=/var \
                --disable-logger     \
                --disable-whois      \
                --disable-rcp        \
                --disable-rexec      \
                --disable-rlogin     \
                --disable-rsh        \
                --disable-servers
    make
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/sbin
    mv -v $PKG/usr/{,s}bin/ifconfig
    pack inetutils 2.8
}

b_less() {
    ./configure --prefix=/usr --sysconfdir=/etc
    make
    make DESTDIR=$PKG install
    pack less 704
}

b_perl() {
    export BUILD_ZLIB=False
    export BUILD_BZIP2=0
    sh Configure -des                                          \
                 -D prefix=/usr                                \
                 -D vendorprefix=/usr                          \
                 -D privlib=/usr/lib/perl5/5.44/core_perl      \
                 -D archlib=/usr/lib/perl5/5.44/core_perl      \
                 -D sitelib=/usr/lib/perl5/5.44/site_perl      \
                 -D sitearch=/usr/lib/perl5/5.44/site_perl     \
                 -D vendorlib=/usr/lib/perl5/5.44/vendor_perl  \
                 -D vendorarch=/usr/lib/perl5/5.44/vendor_perl \
                 -D man1dir=/usr/share/man/man1                \
                 -D man3dir=/usr/share/man/man3                \
                 -D pager="/usr/bin/less -isR"                 \
                 -D useshrplib                                 \
                 -D usethreads
    make
    make DESTDIR=$PKG install
    unset BUILD_ZLIB BUILD_BZIP2
    pack perl 5.44.0
}

b_autoconf() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack autoconf 2.73
}

b_automake() {
    ./configure --prefix=/usr --docdir=/usr/share/doc/automake-1.18.1
    make
    make DESTDIR=$PKG install
    pack automake 1.18.1
}

b_openssl() {
    ./config --prefix=/usr         \
             --openssldir=/etc/ssl \
             --libdir=lib          \
             shared                \
             zlib-dynamic
    make
    make DESTDIR=$PKG INSTALL_LIBS= MANSUFFIX=ssl install
    # pwpm ships /etc as plain config files, and OpenSSL puts a symlink in
    # /etc/ssl/misc (tsget -> tsget.pl). Make each link a copy of its target.
    local l
    while IFS= read -r l; do
        cp -v --remove-destination "$(readlink -f "$l")" "$l"
    done < <(find $PKG/etc -type l)
    mv -v $PKG/usr/share/doc/openssl $PKG/usr/share/doc/openssl-4.0.1
    cp -vfr doc/* $PKG/usr/share/doc/openssl-4.0.1
    pack openssl 4.0.1
}

b_libelf() {
    ./configure --prefix=/usr        \
                --disable-debuginfod \
                --enable-libdebuginfod=dummy
    make -C lib
    make -C libelf
    make -C libelf DESTDIR=$PKG install
    install -vDm644 config/libelf.pc $PKG/usr/lib/pkgconfig/libelf.pc
    rm $PKG/usr/lib/libelf.a
    pack libelf 0.195
}

b_libffi() {
    # The book uses --with-gcc-arch=native (code for this CPU only) and says to
    # name the least capable CPU instead when the result goes to other
    # machines. Idua's does: x86-64, the baseline every 64-bit PC runs.
    ./configure --prefix=/usr    \
                --disable-static \
                --with-gcc-arch=x86-64
    make
    make DESTDIR=$PKG install
    PKGREL=2 pack libffi 3.8.0  # 2: rebuilt generic (1 was tuned to the build CPU)
}

b_sqlite() {
    python3 -m zipfile -e ../sqlite-doc-3530400.zip .
    ./configure --prefix=/usr     \
                --disable-static  \
                --enable-fts{4,5} \
                CPPFLAGS="-D SQLITE_ENABLE_COLUMN_METADATA=1 \
                          -D SQLITE_ENABLE_UNLOCK_NOTIFY=1   \
                          -D SQLITE_ENABLE_DBSTAT_VTAB=1     \
                          -D SQLITE_SECURE_DELETE=1"
    make LDFLAGS.rpath=""
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/share/doc
    cp -v -R sqlite-doc-3530400 -T $PKG/usr/share/doc/sqlite-3.53.4
    pack sqlite 3.53.4
}

b_mpdecimal() {
    ./configure --prefix=/usr    \
                --disable-static \
                --docdir=/usr/share/doc/mpdecimal-4.0.1
    make
    make DESTDIR=$PKG install
    pack mpdecimal 4.0.1
}

b_python() {
    patch -Np1 -i ../Python-3.14.7-openssl_4-1.patch
    ./configure --prefix=/usr          \
                --enable-shared        \
                --with-system-expat    \
                --enable-optimizations \
                --without-static-libpython
    make
    # Also installs pip (ensurepip) into $PKG, so pip belongs to this package.
    make DESTDIR=$PKG install
    mkdir -p $PKG/etc
    cat > $PKG/etc/pip.conf << EOF
[global]
root-user-action = ignore
disable-pip-version-check = true
EOF
    install -v -dm755 $PKG/usr/share/doc/python-3.14.7/html
    tar --strip-components=1  \
        --no-same-owner       \
        --no-same-permissions \
        -C $PKG/usr/share/doc/python-3.14.7/html \
        -xvf ../python-3.14.7-docs-html.tar.bz2
    pack python 3.14.7
}

# The book's two pip commands for a Python module, with pip installing into
# $PKG (--root) instead of /. --ignore-installed and --no-deps make pip put
# every file of this module in $PKG even when it's installed already (a
# rebuild), and nothing else.
pip_module() {
    pip3 wheel -w dist --no-cache-dir --no-build-isolation --no-deps $PWD
    pip3 install --no-index --find-links dist \
                 --root=$PKG --ignore-installed --no-deps "$1"
}

b_flitcore() {
    pip_module flit_core
    pack flit-core 4.0.2
}

b_packaging() {
    pip_module packaging
    pack packaging 26.3
}

b_wheel() {
    pip_module wheel
    pack wheel 0.48.0
}

b_setuptools() {
    pip_module setuptools
    pack setuptools 84.0.0
}

b_meson() {
    pip_module meson
    install -vDm644 data/shell-completions/bash/meson $PKG/usr/share/bash-completion/completions/meson
    install -vDm644 data/shell-completions/zsh/_meson $PKG/usr/share/zsh/site-functions/_meson
    pack meson 1.12.0
}


# ================= batch 4: 8.60–8.82 (no GRUB: Idua boots with Limine) =================

b_kmod() {
    mkdir -p build
    cd       build
    meson setup --prefix=/usr ..    \
                --buildtype=release \
                -D manpages=false
    ninja
    DESTDIR=$PKG ninja install
    pack kmod 34.2
}

b_coreutils() {
    patch -Np1 -i ../coreutils-9.11-i18n-1.patch
    autoreconf -fv
    automake -af
    FORCE_UNSAFE_CONFIGURE=1 ./configure \
                --prefix=/usr
    make
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/sbin $PKG/usr/share/man/man8
    mv -v $PKG/usr/bin/chroot $PKG/usr/sbin
    mv -v $PKG/usr/share/man/man1/chroot.1 $PKG/usr/share/man/man8/chroot.8
    sed -i 's/"1"/"8"/' $PKG/usr/share/man/man8/chroot.8
    pack coreutils 9.11
}

b_diffutils() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack diffutils 3.12
}

b_findutils() {
    ./configure --prefix=/usr --localstatedir=/var/lib/locate
    make
    make DESTDIR=$PKG install
    pack findutils 4.11.0
}

b_groff() {
    # Paper size: A4 (the book: letter in the US, A4 elsewhere).
    PAGE=A4 ./configure --prefix=/usr
    make -j1
    make DESTDIR=$PKG install
    pack groff 1.24.1
}

b_gzip() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack gzip 1.14
}

b_iproute2() {
    sed -i /ARPD/d Makefile
    rm -fv man/man8/arpd.8
    make NETNS_RUN_DIR=/run/netns
    make DESTDIR=$PKG SBINDIR=/usr/sbin install
    install -vDm644 COPYING README* -t $PKG/usr/share/doc/iproute2-7.1.0
    pack iproute2 7.1.0
}

b_kbd() {
    patch -Np1 -i ../kbd-2.10.0-backspace-1.patch
    sed -i '/RESIZECONS_PROGS=/s/yes/no/' configure
    sed -i 's/resizecons.8 //' docs/man/man8/Makefile.in
    ./configure --prefix=/usr --disable-vlock
    make
    make DESTDIR=$PKG install
    mkdir -p $PKG/usr/share/doc
    cp -R -v docs/doc -T $PKG/usr/share/doc/kbd-2.10.0
    pack kbd 2.10.0
}

b_libpipeline() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack libpipeline 1.5.8
}

b_make() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack make 4.4.1
}

b_patch() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    pack patch 2.8
}

b_tar() {
    patch -Np1 -i ../tar-1.35-acl_fix-1.patch
    FORCE_UNSAFE_CONFIGURE=1  \
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    make DESTDIR=$PKG -C doc install-html docdir=/usr/share/doc/tar-1.35
    pack tar 1.35
}

b_texinfo() {
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    make DESTDIR=$PKG TEXMF=/usr/share/texmf install-tex
    pack texinfo 7.3
    # The book's optional rebuild of the info index, now with the new
    # install-info. The index belongs to no package, so this is safe.
    pushd /usr/share/info
      rm -v dir
      for f in *
        do install-info $f dir 2>/dev/null || true   # (|| true: set -e)
      done
    popd
}

b_vim() {
    echo '#define SYS_VIMRC_FILE "/etc/vimrc"' >> src/feature.h
    ./configure --prefix=/usr
    make
    make DESTDIR=$PKG install
    ln -sv vim $PKG/usr/bin/vi
    for L in  $PKG/usr/share/man/{,*/}man1/vim.1; do
        ln -sv vim.1 $(dirname $L)/vi.1
    done
    mkdir -p $PKG/usr/share/doc
    ln -sv ../vim/vim92/doc $PKG/usr/share/doc/vim-9.2.1025
    mkdir -p $PKG/etc
    cat > $PKG/etc/vimrc << "EOF"
" Begin /etc/vimrc

" Ensure defaults are set before customizing settings, not after
source $VIMRUNTIME/defaults.vim
let skip_defaults_vim=1

set nocompatible
set backspace=2
set mouse=
syntax on
if (&term == "xterm") || (&term == "putty")
  set background=dark
endif

" End /etc/vimrc
EOF
    pack vim 9.2.1025
}

b_markupsafe() {
    pip_module Markupsafe
    pack markupsafe 3.0.3
}

b_jinja2() {
    pip_module Jinja2
    pack jinja2 3.1.6
}

b_systemd() {
    sed -e 's/GROUP="render"/GROUP="video"/' \
        -e 's/GROUP="sgx", //'               \
        -i rules.d/50-udev-default.rules.in
    mkdir -p build
    cd       build
    meson setup ..                \
          --prefix=/usr           \
          --buildtype=release     \
          -D default-dnssec=no    \
          -D firstboot=false      \
          -D install-tests=false  \
          -D ldconfig=false       \
          -D sysusers=false       \
          -D rpmmacrosdir=no      \
          -D homed=disabled       \
          -D man=disabled         \
          -D mode=release         \
          -D pamconfdir=no        \
          -D dev-kvm-mode=0660    \
          -D nobody-group=nogroup \
          -D sysupdate=disabled   \
          -D ukify=disabled       \
          -D docdir=/usr/share/doc/systemd-261.2
    ninja
    DESTDIR=$PKG ninja install
    mkdir -p $PKG/usr/share/man
    tar -xf ../../systemd-man-pages-261.2.tar.xz \
        --no-same-owner --strip-components=1     \
        -C $PKG/usr/share/man
    # Idua: two links that cost about a second at every boot (measured in
    # QEMU: 1.85 s -> 0.74 s). Their units stay; idua-base's preset file
    # (80-idua.preset) says what's on instead.
    #  - the binfmt_misc automount: sandboxed services touch it while
    #    starting and wait until it's mounted; Idua mounts it at boot
    #  - the old container-image mount in remote-fs.target: machines.target
    #    (off by default on Idua) still pulls it in where it's wanted
    rm -v $PKG/usr/lib/systemd/system/sysinit.target.wants/proc-sys-fs-binfmt_misc.automount \
          $PKG/usr/lib/systemd/system/remote-fs.target.wants/var-lib-machines.mount
    rmdir $PKG/usr/lib/systemd/system/remote-fs.target.wants 2>/dev/null || true
    # Release 2: the two links above. ONLY=systemd /sources/ch8.sh rebuilds it.
    PKGREL=2 pack systemd 261.2
    # On the live system: the machine ID (journald needs it) and the
    # default enabled units. Both are generated, so no package owns them.
    systemd-machine-id-setup
    systemctl preset-all
}

b_dbus() {
    mkdir build
    cd    build
    meson setup --prefix=/usr --buildtype=release --wrap-mode=nofallback ..
    ninja
    DESTDIR=$PKG ninja install
    # A DESTDIR install leaves the launch helper with the wrong mode; the
    # fix from GLFS/BLFS. pack notes the owner and sets it again after install.
    chown -v root:messagebus $PKG/usr/libexec/dbus-daemon-launch-helper
    chmod -v      4750       $PKG/usr/libexec/dbus-daemon-launch-helper
    pack dbus 1.16.2
    mkdir -p /var/lib/dbus
    ln -sfv /etc/machine-id /var/lib/dbus
}

b_mandb() {
    ./configure --prefix=/usr                         \
                --docdir=/usr/share/doc/man-db-2.13.1 \
                --sysconfdir=/etc                     \
                --disable-setuid                      \
                --enable-cache-owner=bin              \
                --with-browser=/usr/bin/lynx          \
                --with-vgrind=/usr/bin/vgrind         \
                --with-grap=/usr/bin/grap
    make
    make DESTDIR=$PKG install
    pack man-db 2.13.1
}

b_procps() {
    ./configure --prefix=/usr                           \
                --docdir=/usr/share/doc/procps-ng-4.0.7 \
                --disable-static                        \
                --disable-kill                          \
                --enable-watch8bit                      \
                --with-systemd
    make
    make DESTDIR=$PKG install
    pack procps-ng 4.0.7
}

b_utillinux() {
    ./configure --bindir=/usr/bin     \
                --libdir=/usr/lib     \
                --runstatedir=/run    \
                --sbindir=/usr/sbin   \
                --disable-chfn-chsh   \
                --disable-login       \
                --disable-nologin     \
                --disable-su          \
                --disable-setpriv     \
                --disable-runuser     \
                --disable-pylibmount  \
                --disable-liblastlog2 \
                --disable-static      \
                --without-python      \
                ADJTIME_PATH=/var/lib/hwclock/adjtime \
                --docdir=/usr/share/doc/util-linux-2.42.2
    make
    make DESTDIR=$PKG install
    pack util-linux 2.42.2
}

b_e2fsprogs() {
    mkdir -v build
    cd       build
    ../configure --prefix=/usr       \
                 --sysconfdir=/etc   \
                 --enable-elf-shlibs \
                 --disable-libblkid  \
                 --disable-libuuid   \
                 --disable-uuidd     \
                 --disable-fsck
    make
    make DESTDIR=$PKG install
    rm -fv $PKG/usr/lib/{libcom_err,libe2p,libext2fs,libss}.a
    # The book's install-info lines are done by pack, for every manual.
    gunzip -v $PKG/usr/share/info/libext2fs.info.gz
    makeinfo -o      doc/com_err.info ../lib/et/com_err.texinfo
    install -v -m644 doc/com_err.info $PKG/usr/share/info
    pack e2fsprogs 1.47.4
}

# ================= batch 5: the book's 8.84 Stripping and 8.85 Cleaning Up =================

# One-time: every package built before pack learned to strip gets the same
# treatment now. Its saved archive is unpacked, slimmed, packed again and
# reinstalled, so pwpm's records match the stripped files and the .la files
# pwpm removes are gone from its records too.
repack_all() (
    set -e
    local name ver arc dir n log before after
    local ownlist=$LOGS/owners-before-repack.tsv line path rest
    [ -e "$LOGS/repack.done" ] && exit 0
    echo
    echo "8.84 stripping: repacking the packages built before pack stripped them"
    # pwpm records every file as root:root, so a reinstall would reset files
    # like dbus's launch helper (group messagebus). Note them all first
    # (once, so a rerun after a failure still has the original list) and
    # set them again at the end.
    [ -e "$ownlist" ] ||
        find /usr -xdev ! -type l \( ! -uid 0 -o ! -gid 0 \) -printf '%U:%G\t%m\t%p\n' > "$ownlist"
    while read -r name ver; do
        [ -e "$LOGS/repacked-$name" ] && continue
        arc=$PKGS/$name-$ver-x86_64.pkg.tar.zst
        dir=$STAGE/repack-$name
        log=$LOGS/repack-$name.log
        rm -rf "$dir"
        mkdir -p "$dir"
        tar --zstd -xpf "$arc" -C "$dir"
        n=$(slim "$dir" 2> "$log")
        if [ "$n" -gt 0 ]; then
            before=$(stat -c %s "$arc")
            rm -f "$dir/.pwpm/files.tsv"
            if ! { (cd "$PKGS" && pwpm -b "$dir/.pwpm/pkg.def" --progress classic) &&
                   pwpm -i "$arc" --progress classic; } >> "$log" 2>&1; then
                echo "✗ repacking $name failed. Last lines of $log:"
                tail -n 20 "$log"
                exit 1
            fi
            after=$(stat -c %s "$arc")
            awk -v n="$name" -v c="$n" -v a="$before" -v b="$after" \
                'BEGIN { printf "✓ %-12s %5d files  %8.1f MB → %6.1f MB\n", n, c, a/1048576, b/1048576 }'
        else
            printf '  %-12s nothing to strip\n' "$name"
        fi
        rm -rf "$dir"
        touch "$LOGS/repacked-$name"
    done < <(pwpm -l)
    while IFS= read -r line; do
        path=${line##*$'\t'}
        rest=${line%$'\t'*}
        [ -e "$path" ] && [ ! -L "$path" ] || continue
        chown "${rest%%$'\t'*}" "$path"
        chmod "${rest#*$'\t'}" "$path"
    done < "$ownlist"
    ldconfig
    touch "$LOGS/repack.done"
)

# The book's 8.85, live: none of these files belong to a package.
cleanup_ch8() (
    set -e
    [ -e "$LOGS/cleanup.done" ] && exit 0
    echo
    echo "8.85 cleaning up"
    # rm -rf /tmp/{*,.*} in the book; find does the same without trying . and ..
    find /tmp -mindepth 1 -delete
    # .la files left over from chapters 6 and 7 (the packages' own are gone)
    find /usr/lib /usr/libexec -name \*.la -delete -print
    # the temporary cross-compiler from chapters 6 and 7
    find /usr -depth -name $(uname -m)-lfs-linux-gnu\* -print0 | xargs -0r rm -rfv
    if id tester >/dev/null 2>&1; then
        userdel -r tester
    fi
    touch "$LOGS/cleanup.done"
)

# section, tarball name (without .tar.*), function, book SBU, then options:
#   flat       the tarball has no top folder
#   dir=NAME   the tarball unpacks into NAME instead of its own name
#   id=NAME    use NAME for the log and done marker (for a tarball built twice)
PACKAGES=(
    "8.3  man-pages-6.18     b_manpages  0.1"
    "8.4  iana-etc-20260805  b_ianaetc   0.1"
    "8.5  glibc-2.44         b_glibc     11"
    "8.5b tzdata2026c        b_tzdata    0.1  flat"
    "8.6  zlib-1.3.2         b_zlib      0.1"
    "8.7  bzip2-1.0.8        b_bzip2     0.1"
    "8.8  xz-5.8.3           b_xz        0.1"
    "8.9  lz4-1.10.0         b_lz4       0.1"
    "8.10 zstd-1.5.7         b_zstd      0.4"
    "8.11 file-5.48          b_file      0.1"
    "8.12 readline-8.3       b_readline  0.1"
    "8.13 pcre2-10.47        b_pcre2     0.3"
    "8.14 m4-1.4.21          b_m4        0.3"
    "8.15 bc-7.0.3           b_bc        0.1"
    "8.16 flex-2.6.4         b_flex      0.1"
    "8.17 tcl8.6.18-src      b_tcl       2.8  dir=tcl8.6.18"
    "8.18 expect5.45.4       b_expect    0.2"
    "8.19 dejagnu-1.6.3      b_dejagnu   0.1"
    "8.20 ninja-1.13.2       b_ninja     0.3"
    "8.21a Python-3.14.7     b_python_temp 0.5 id=python-temp"
    "8.21 pkgconf-3.0.5      b_pkgconf   0.1"
    "8.22 binutils-2.47      b_binutils  1.6"
    "8.23 gmp-6.3.0          b_gmp       0.3"
    "8.24 mpfr-4.2.2         b_mpfr      0.2"
    "8.25 mpc-1.4.1          b_mpc       0.1"
    "8.26 attr-2.6.0         b_attr      0.1"
    "8.27 acl-2.4.0          b_acl       0.1"
    "8.28 libcap-2.78        b_libcap    0.1"
    "8.29 libxcrypt-4.5.2    b_libxcrypt 0.1"
    "8.30 shadow-4.20.2      b_shadow    0.1"
    "8.31 gawk-5.4.1         b_gawk      0.2"
    "8.32 gcc-16.2.0         b_gcc       53"
    "8.33 ncurses-6.6        b_ncurses   0.2"
    "8.34 sed-4.10           b_sed       0.4"
    "8.35 psmisc-23.7        b_psmisc    0.1"
    "8.36 gettext-1.0        b_gettext   2.1"
    "8.37 bison-3.8.2        b_bison     2.1"
    "8.38 grep-3.12          b_grep      0.5"
    "8.39 bash-5.3           b_bash      1.4"
    "8.40 libtool-2.6.2      b_libtool   0.6"
    "8.41 gdbm-1.26          b_gdbm      0.2"
    "8.42 gperf-3.3          b_gperf     0.2"
    "8.43 expat-2.8.3        b_expat     0.1"
    "8.44 inetutils-2.8      b_inetutils 0.3"
    "8.45 less-704           b_less      0.1"
    "8.46 perl-5.44.0        b_perl      1.3"
    "8.47 autoconf-2.73      b_autoconf  0.1"
    "8.48 automake-1.18.1    b_automake  0.1"
    "8.49 openssl-4.0.1      b_openssl   1.9"
    "8.50 elfutils-0.195     b_libelf    0.3"
    "8.51 libffi-3.8.0       b_libffi    1.7"
    "8.52 sqlite-autoconf-3530400 b_sqlite 0.4"
    "8.53 mpdecimal-4.0.1    b_mpdecimal 0.1"
    "8.54 Python-3.14.7      b_python    2.7"
    "8.55 flit_core-4.0.2    b_flitcore  0.1"
    "8.56 packaging-26.3     b_packaging 0.1"
    "8.57 wheel-0.48.0       b_wheel     0.1"
    "8.58 setuptools-84.0.0  b_setuptools 0.1"
    "8.59 meson-1.12.0       b_meson     0.1"
    "8.60 kmod-34.2          b_kmod      0.1"
    "8.61 coreutils-9.11     b_coreutils 1.2"
    "8.62 diffutils-3.12     b_diffutils 0.4"
    "8.63 findutils-4.11.0   b_findutils 0.9"
    "8.64 groff-1.24.1       b_groff     0.6"
    "8.66 gzip-1.14          b_gzip      0.1"
    "8.67 iproute2-7.1.0     b_iproute2  0.1"
    "8.68 kbd-2.10.0         b_kbd       0.1"
    "8.69 libpipeline-1.5.8  b_libpipeline 0.1"
    "8.70 make-4.4.1         b_make      0.6"
    "8.71 patch-2.8          b_patch     0.2"
    "8.72 tar-1.35           b_tar       0.5"
    "8.73 texinfo-7.3        b_texinfo   0.4"
    "8.74 vim-9.2.1025       b_vim       3.3"
    "8.75 markupsafe-3.0.3   b_markupsafe 0.1"
    "8.76 jinja2-3.1.6       b_jinja2    0.1"
    "8.77 systemd-261.2      b_systemd   1.2"
    "8.78 dbus-1.16.2        b_dbus      0.1"
    "8.79 man-db-2.13.1      b_mandb     0.3"
    "8.80 procps-ng-4.0.7    b_procps    0.1"
    "8.81 util-linux-2.42.2  b_utillinux 0.5"
    "8.82 e2fsprogs-1.47.4   b_e2fsprogs 0.4"
)

# ---------- the machinery (as in ch6.sh/ch7.sh, plus $PKG and test logs) ----------

build() {
    local sec=$1 dir=$2 fn=$3 book=$4 flat="" srcdir opt id
    shift 4
    srcdir=$dir
    id=$dir
    for opt in "$@"; do
        case $opt in
            flat) flat=1 ;;
            dir=*) srcdir=${opt#dir=} ;;
            id=*) id=${opt#id=} ;;
        esac
    done
    local log=$LOGS/$id.log done=$LOGS/$id.done
    local name=${dir%-*}

    if [ -n "${ONLY:-}" ]; then
        if [ "$id" != "$dir" ]; then
            # An entry with its own id= shares its tarball with another entry
            # (python-temp and Python), so only its id selects it.
            [ "$ONLY" = "$id" ] || return 0
        elif [ "$ONLY" != "$name" ] && [ "$ONLY" != "$dir" ]; then
            return 0
        fi
    fi
    if [ -e "$done" ] && [ -z "${ONLY:-}" ]; then
        printf '  %-5s %-19s already built, skipping\n' "$sec" "$id"
        return 0
    fi

    local tarballs=(/sources/"$dir".tar.*)
    if [ ! -e "${tarballs[0]}" ] || [ ${#tarballs[@]} -ne 1 ]; then
        echo "✗ $sec $dir: expected one $dir.tar.* in /sources, found: ${tarballs[*]}"
        exit 1
    fi

    printf '▸ %-5s %-19s building...' "$sec" "$id"
    cd /sources
    rm -rf "$srcdir"
    export PKG=$STAGE/$id TESTLOG=$LOGS/$id.test.log
    rm -rf "$PKG"
    mkdir -p "$PKG"
    local start=$EPOCHREALTIME
    (
        set -e
        if [ -n "$flat" ]; then
            mkdir "$srcdir"
            tar -xf "${tarballs[0]}" -C "$srcdir"
        else
            tar -xf "${tarballs[0]}"
        fi
        cd "$srcdir"
        "$fn"
    ) > "$log" 2>&1
    local status=$?
    local secs sbu
    secs=$(awk -v a="$start" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }')
    sbu=$(awk -v s="$secs" -v u="$SBU" 'BEGIN { printf "%.1f", s / u }')

    if [ $status -ne 0 ]; then
        printf '\r\033[K✗ %-5s %-19s FAILED after %ss\n\n' "$sec" "$id" "$secs"
        echo "Last lines of $log:"
        tail -n 25 "$log"
        echo
        echo "The unpacked source is still in /sources/$srcdir."
        echo "Nothing was installed for this package unless the log shows pwpm -i."
        echo "Send Claude the lines above. Run the script again to retry."
        exit 1
    fi

    cd /sources
    rm -rf "$srcdir"
    touch "$done"
    local note=""
    if [ -s "$TESTLOG" ]; then
        local fails
        fails=$(grep -cE '^(FAIL|XPASS|ERROR)' "$TESTLOG" || true)
        note="  tests: $fails failed (log: ${TESTLOG##*/})"
    fi
    printf '\r\033[K✓ %-5s %-19s %6ss  %4s SBU  (book %s)%s\n' "$sec" "$id" "$secs" "$sbu" "$book" "$note"
    printf '%s %s %s %s %s%s\n' "$sec" "$id" "$secs" "$sbu" "$book" "$note" >> "$LOGS/times.txt"
}

echo "LFS chapter 8 inside the chroot: MAKEFLAGS=${MAKEFLAGS:-}"
echo "Logs: $LOGS   packages: $PKGS"
echo
repair_infodir || { echo "The info index repair failed; send Claude the lines above."; exit 1; }
for p in "${PACKAGES[@]}"; do
    # shellcheck disable=SC2086
    build $p
done
if [ -z "${ONLY:-}" ]; then
    repack_all || { echo "Repacking stopped; send Claude the lines above. Run the script again to go on."; exit 1; }
    cleanup_ch8 || { echo "The cleanup stopped; send Claude the lines above."; exit 1; }
fi
echo
echo "Chapter 8 is done. pwpm -l lists what's installed."
if [ -e "$LOGS/shadow-4.20.2.done" ] && ! grep -q '^root:\$' /etc/shadow 2>/dev/null; then
    echo "Set root's password now (the book's last step for Shadow):  passwd root"
fi
