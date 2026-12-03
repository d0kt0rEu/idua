# pwpm — the Idua package manager

"pacman wannabe package manager". Rust; the package Idua installs is a static binary
(`scripts/pack-pwpm.sh`), so it keeps working whatever happens to the C library.
Binary `.pkg.tar.zst` packages built from PKGBUILD-style recipes; plain-file database;
runtime dependencies first.

Status: **`-b`, `-i` (files and the online repo), `-U`/`-Ua`/`-Us`/`-Uas`, `-y`, `-f`, `-q`, `-l` and `-o` work.**
Everything else is design. The online repo is [ppr](https://github.com/d0kt0rEu/ppr): see
[Installing from the repo](#installing-from-the-repo) and [docs/ppr.md](../docs/ppr.md).

## Commands (draft)

Flags are pacman-style: `-Ua`, `-Us`, `-Uas`.
Every package has a `system` field: the LFS base, idua-base, the kernel, firmware and pwpm are
`system = true`, and only `-Us` (or `-Uas`) updates those; plain `-U` says how many are waiting.

| Short | Long | What it does |
|-------|------|--------------|
| `-i`  | `--install NAME…` | Install from the repo, with the dependencies that aren't installed |
| `-i`  | `--install FILE` | Install a package file (`--overwrite`: replace files no package owns) |
| `-r`  | `--remove PKG…` | Uninstall, keep it in the cache. `--purge` also deletes the cached copy |
| `-c`  | `--change-version PKG VER` | Switch a package to a version (needs it in the cache or repo) |
| `-U`  | `--update [PKG…]` | Update the given packages; none given: same as `-Ua` |
| `-Ua` |  | Update all non-system packages the repo has newer |
| `-Us` |  | Update system packages |
| `-Uas`|  | Update everything |
| `-b`  | `--build DIR/.pwpm/pkg.def` | Pack a laid-out folder into a package (`--repo`: pack small for the repo) |
| `-f`  | `--find TEXT` | Search the repo by name |
| `-q`  | `--query PKG` | Installed and repo version, license, dependencies |
| `-l`  | `--list [PKG]` | List installed packages, or one package's files |
|       | `--root DIR` | Work on the system in DIR instead of `/` |
| `-o`  | `--owns` | Which package owns a file |
| `-y`  | `--refresh` | Refresh the repo index (`-i NAME` and `-U` do it themselves) |
|       | `--keygen FILE` | New signing key for a repo (FILE secret, FILE.pub public) |
|       | `--index DIR --key FILE --files URL` | Write a signed `DIR/index.toml` for the packages in DIR |
| `-C`  | `--clean` | Clean the cache |

**Output:** Map is the default progress view, Bars and Classic are options (`--progress bars|classic`)
([motion mockup](https://claude.ai/artifact/QG9DvCtzxdV7Zu1jyGuLFx)). Animation never adds time:
it draws real progress, and jumps to done when work finishes early. Lines fit the terminal width,
light and dark palettes, 256-colour fallback without truecolor. On the Linux console (`TERM=linux`):
16 colours, the classic bar and an ASCII spinner, since its font has no block or braille characters.

## Package format (draft v1)

```
bat-0.25.0-1-x86_64.pkg.tar.zst
├── .pwpm/
│   ├── pkg.def        fixed name, the only one
│   ├── files.tsv      any name, declared in pkg.def
│   ├── install.sh     any name, declared in pkg.def as [meta] script
│   └── triggers.toml  any name, declared in pkg.def (not used yet)
└── usr/               payload, mirrors the real system
```

`.pwpm/pkg.def` is the one fixed entry point and declares every other metadata file by name.
Payload installs only into `/usr`; `/etc` and `/var` entries are created from declarations in pkg.def, never shipped as files.

A package is **rejected before anything touches the disk** if:

- pkg.def is missing, doesn't parse, has an unknown key (`#[serde(deny_unknown_fields)]`) or lacks a required field
- `.pwpm/` holds an undeclared file, or a declared file is missing
- metadata names use anything but `A–Z a–z 0–9 . _ + -`, leave `.pwpm/`, or contain `..`
- package names aren't lowercase `a–z 0–9` then `+ . _ -`
- payload and file list differ in any entry, size, permissions or sha256
- payload paths aren't valid UTF-8, are absolute, contain `..`, control characters, tabs or newlines (spaces and other Unicode are fine)
- it has device files, undeclared setuid, or symlinks pointing outside the system
- a path would be owned by two packages (checked for the whole transaction before any write)
- `format` is a version pwpm doesn't know

## Packing: `pwpm -b ./bat/.pwpm/pkg.def`

Packs the folder that holds `.pwpm/` (already laid out: pkg.def, its declared files, payload under `usr/`)
into `bat-0.25.0-1-x86_64.pkg.tar.zst`.

1. Read pkg.def and check it with the same strict rules as install: a package that packs always installs.
2. Generate the file list (size, mode, sha256) under the name pkg.def declares; if one exists, verify it instead of overwriting.
3. Write the archive in a fixed order, every file owned by root, fixed timestamp: byte-identical output, no fakeroot needed.
4. Packages carry no signature of their own: the repo index signs every package's sha256 (see below).

**Compression**, as Arch does it: packages you build for yourself (the LFS system, a kernel)
pack fast at zstd level 3; `--repo` packs at level 19 for packages people download (CI uses it).
Unpacking is fast either way, and each level gives byte-identical packages on any machine.

**Speed and the screen:** pwpm runs at low priority (nice 10) with all CPU threads but one
(fewer on machines short of memory). The map draws only when something changed, at most
4 frames a second, 1 while packing: measured with `bench.sh`, it adds no time.

`./bench.sh [MB] [--repo]` packs a throwaway package with and without the map and prints both times.

## Installing: `pwpm -i bat-0.25.0-1-x86_64.pkg.tar.zst`

Nothing on the system changes until every check has passed:

1. Unpack into `/var/lib/pwpm/staging/`, never following a symlink or leaving that folder.
2. The same checks as `-b`, and every file's sha256 against `files.tsv`.
3. Conflicts: a file may not belong to another package; files no package owns
   (like LFS's temporary tools) are replaced only with `--overwrite`.

Then each file is moved into place with `rename()`, which swaps it in one step: a running
program, even the C library, keeps its old copy. Files the old version had and the new one
doesn't are removed. The package is recorded in `/var/lib/pwpm/local/<name>/` (`pkg.def` and
`files.tsv`, plain text).

`[meta] script = "install.sh"`: a bash script pwpm runs after every install and upgrade (users, ldconfig,
info manuals, `/etc` links: what pacman's `.install` files do). It runs inside the system the package went
into (through `chroot` with `--root`), gets `PWPM_VERSION` and, on upgrades, `PWPM_OLD_VERSION`, and must
be safe to run again. pwpm keeps a copy next to the package's database entry.

`[install]` in pkg.def:

- `config = ["etc/foo.conf"]`: shipped as `usr/share/factory/etc/foo.conf`, copied to `/etc`
  on install. If you've edited `/etc/foo.conf`, it's kept and the package's version is saved as `.new`.
- `setuid = ["usr/bin/passwd"]`: the only files allowed to be setuid/setgid.

## Installing from the repo

`pwpm -i curl` refreshes the index, works out what curl needs that isn't installed
(dependencies first; one that's installed counts, whatever its version), downloads all of it
into `/var/cache/pwpm/pkg/`, and only then installs, so a dropped connection leaves nothing
half done. `pwpm -U` does the same for every installed package the repo has newer;
it never downgrades one you built yourself.

What's trusted, and why that's enough:

- **The index is signed** (ed25519). The signature line is the index's first line, so the
  two always arrive together. pwpm checks it against the keys in `/usr/share/pwpm/keys/`
  (idua-base ships ppr's) and `/etc/pwpm/keys/` (your own); anything else is refused.
- **Every package is checked against the index**: exact size and sha256, while it downloads.
  So where the file comes from doesn't matter: GitHub, a mirror, a cache, plain http.
- **No going back:** the index says when it was made, and pwpm never swaps the one it has
  for an older one, so nobody can quietly serve last month's packages (with last month's holes).
- **File names are fixed** by name, version, release and arch, so an index can't point a
  download anywhere but a plain file in the cache.

The index's address is ppr's unless `/etc/pwpm/repo.toml` says otherwise:
`index = "https://.../index.toml"`. HTTPS uses rustls with Mozilla's roots built in, so it
works before the system has CA certificates.
