# rust 1.97.1, as in BLFS (page rust)
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    tar -xf "$SOURCES/rustc-1.97.1-src.tar.xz"
    cd "$(find . -mindepth 1 -maxdepth 1 -type d | head -n1)"
    cat << EOF > bootstrap.toml
# See bootstrap.toml.example for more possible options,
# and see src/bootstrap/defaults/bootstrap.dist.toml for a few options
# automatically set when building from a release tarball
# (unfortunately, we have to override many of them).

# Tell x.py that the editors have reviewed the content of this file
# and updated it to follow the major changes of the building system,
# so x.py will not warn users to review that information.
change-id = 154587

[llvm]
# When using the system installed copy of LLVM, prefer the shared libraries
link-shared = true

# If building the shipped LLVM source, only enable the x86 target
# instead of all the targets supported by LLVM.
targets = "X86"

[build]
description = "for BLFS %relnum;"

# Omit the documentation to save time and space (the default is to build them).
docs = false

# Only install these extended tools. Cargo, clippy, rustdoc, and rustfmt
# are installed by a default rustup installation, and rust-src is needed
# to build the Rust code in Linux kernel (in case you need such a kernel
# feature).
tools = ["cargo", "clippy", "rustdoc", "rustfmt", "src"]

[install]
prefix = "/opt/rustc-1.97.1"
docdir = "share/doc/rustc-1.97.1"

[rust]
channel = "stable"

# Enable the same optimizations as the official upstream build.
lto = "thin"
codegen-units = 1

# Don't build llvm-bitcode-linker which is only useful for the NVPTX
# backend that we don't enable.
llvm-bitcode-linker = false

[target.x86_64-unknown-linux-gnu]
llvm-config = "/usr/bin/llvm-config"

[target.i686-unknown-linux-gnu]
llvm-config = "/usr/bin/llvm-config"
EOF
    export LIBSSH2_SYS_USE_PKG_CONFIG=1
    export LIBSQLITE3_SYS_USE_PKG_CONFIG=1
    ./x.py build
    PATH+=:$PWD/fake-git \
    ./x.py test --no-fail-fast | tee rustc-testlog
    grep '^test result:' rustc-testlog |
     awk '{sum1 += $4; sum2 += $6} END { print sum1 " passed; " sum2 " failed" }'
    unset LIB{SSH2,SQLITE3}_SYS_USE_PKG_CONFIG
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    mkdir -pv "$pkgdir"/opt/rustc-1.97.1
    ln -svfn rustc-1.97.1 "$pkgdir"/opt/rustc
    ./x.py install
    rm -fv "$pkgdir"/opt/rustc-1.97.1/share/doc/rustc-1.97.1/*.old
    mkdir -p "$pkgdir/opt/rustc-1.97.1/share/doc"
    install -vm644 README.md "$pkgdir"/opt/rustc-1.97.1/share/doc/rustc-1.97.1
    install -vdm755 "$pkgdir"/usr/share/zsh/site-functions
    ln -sfv /opt/rustc/share/zsh/site-functions/_cargo "$pkgdir"/usr/share/zsh/site-functions
    mkdir -p "$pkgdir/usr/share/bash-completion"
    mv -v "$pkgdir"/etc/bash_completion.d/cargo "$pkgdir"/usr/share/bash-completion/completions
}
