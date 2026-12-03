# pwpm — the Idua package manager

"pacman wannabe package manager". Rust, built as a static binary.
Binary `.pkg.tar.zst` packages built from PKGBUILD-style recipes; plain-file database;
runtime dependencies first.

Status: **`-b`, `-i`, `-l` and `-o` work.** Everything else is design.

## Commands (draft)

Flags are pacman-style and short flags combine: `-Uas` = `-U -a -s`.
Every recipe has a `system` field; the LFS base is `system = true`, which is what `-Us` updates.

| Short | Long | What it does |
|-------|------|--------------|
| `-i`  | `--install FILE` | Install a package file (`--overwrite`: replace files no package owns) |
| `-r`  | `--remove PKG…` | Uninstall, keep it in the cache. `--purge` also deletes the cached copy |
| `-c`  | `--change-version PKG VER` | Switch a package to a version (needs it in the cache or repo) |
| `-U`  | `--update PKG…` | Update the given packages |
| `-Ua` | `--update --all` | Update all non-system packages |
| `-Us` | `--update --system` | Update system packages |
| `-Uas`| `--update --all --system` | Update everything |
| `-b`  | `--build DIR/.pwpm/pkg.def` | Pack a laid-out folder into a package (`--repo`: pack small for the repo) |
| `-f`  | `--find` | Search |
| `-q`  | `--query` | Package info |
| `-l`  | `--list` | List installed |
|       | `--root DIR` | Work on the system in DIR instead of `/` |
| `-o`  | `--owns` | Which package owns a file |
| `-y`  | `--refresh` | Refresh the repo index |
| `-C`  | `--clean` | Clean the cache |

**Output:** Map is the default progress view, Bars and Classic are options (`--progress bars|classic`)
([motion mockup](https://claude.ai/artifact/QG9DvCtzxdV7Zu1jyGuLFx)). Animation never adds time:
it draws real progress, and jumps to done when work finishes early. Lines fit the terminal width,
light and dark palettes, 256-colour fallback without truecolor.

## Package format (draft v1)

```
bat-0.25.0-1-x86_64.pkg.tar.zst
├── .pwpm/
│   ├── pkg.def        fixed name, the only one
│   ├── files.tsv      any name, declared in pkg.def
│   └── triggers.toml  any name, declared in pkg.def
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
4. Optional `--sign` writes a detached signature next to it (not written yet).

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

`[install]` in pkg.def:

- `config = ["etc/foo.conf"]`: shipped as `usr/share/factory/etc/foo.conf`, copied to `/etc`
  on install. If you've edited `/etc/foo.conf`, it's kept and the package's version is saved as `.new`.
- `setuid = ["usr/bin/passwd"]`: the only files allowed to be setuid/setgid.
