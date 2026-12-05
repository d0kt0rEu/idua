# rust 1.97.1, as in BLFS (page rust), edited by hand: installed into /usr, not
# /opt/rustc (so cargo and rustc are on PATH for every Rust recipe), no test
# suite (an hour, and some tests need the network), DESTDIR install, and rustc's
# default codegen units without LTO (BLFS's codegen-units=1 + thin LTO roughly
# doubles the build for a slightly faster compiler).
# shellcheck shell=bash disable=SC2154,SC2164

_top=$PWD   # the work folder: install-recipe.sh starts each step there

build() {
    # The compiler that builds this one (stage0: rust 1.96.0, the version
    # src/stage0 names), from the recipe's sources, checked by their
    # sha256, instead of x.py downloading it during the build: that
    # download failed its own verification on a PC (a cut-off transfer).
    local c
    for c in rustc rust-std cargo; do
        tar -xf "$SOURCES/$c-1.96.0-x86_64-unknown-linux-gnu.tar.xz"
        "./$c-1.96.0-x86_64-unknown-linux-gnu/install.sh" --prefix="$_top/stage0" --disable-ldconfig > /dev/null
    done
    tar -xf "$SOURCES/rustc-1.97.1-src.tar.xz"
    cd rustc-1.97.1-src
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
description = "for Idua"
rustc = "$_top/stage0/bin/rustc"
cargo = "$_top/stage0/bin/cargo"

# Omit the documentation to save time and space (the default is to build them).
docs = false

# Only install these extended tools. Cargo, clippy, rustdoc, and rustfmt
# are installed by a default rustup installation, and rust-src is needed
# to build the Rust code in Linux kernel (in case you need such a kernel
# feature).
tools = ["cargo", "clippy", "rustdoc", "rustfmt", "src"]

[install]
prefix = "/usr"
sysconfdir = "/etc"
docdir = "share/doc/rustc-1.97.1"

[rust]
channel = "stable"
# codegen tests need LLVM's FileCheck; there are no tests here
codegen-tests = false

# Enable the same optimizations as the official upstream build.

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
    unset LIB{SSH2,SQLITE3}_SYS_USE_PKG_CONFIG
    pwd > "$_top/.cwd"
}

package() {
    cd "$(cat "$_top/.cwd")"
    export LIBSSH2_SYS_USE_PKG_CONFIG=1 LIBSQLITE3_SYS_USE_PKG_CONFIG=1
    DESTDIR="$pkgdir" ./x.py install
    rm -fv "$pkgdir"/usr/share/doc/rustc-1.97.1/*.old
    install -vm644 README.md "$pkgdir"/usr/share/doc/rustc-1.97.1
    # cargo's bash completion: where bash-completion looks
    if [ -e "$pkgdir"/etc/bash_completion.d/cargo ]; then
        install -d "$pkgdir"/usr/share/bash-completion/completions
        mv -v "$pkgdir"/etc/bash_completion.d/cargo "$pkgdir"/usr/share/bash-completion/completions/
        rmdir "$pkgdir"/etc/bash_completion.d "$pkgdir"/etc 2>/dev/null || true
    fi
}
