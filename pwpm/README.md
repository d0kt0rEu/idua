# pwpm — the Idua package manager

"pacman wannabe package manager". Rust, built as a static binary.
Binary `.pkg.tar.zst` packages built from PKGBUILD-style recipes; plain-file database;
runtime dependencies first. Status: **design draft, no code yet.**

First piece to write: **`pwpm -b`** (packing), because it's what tracks LFS chapter 8.

## Commands (draft)

Flags are pacman-style and short flags combine: `-Uas` = `-U -a -s`.
Every recipe has a `system` field; the LFS base is `system = true`, which is what `-Us` updates.

| Short | Long | What it does |
|-------|------|--------------|
| `-i`  | `--install PKG…` | Install packages |
| `-r`  | `--remove PKG…` | Uninstall, keep it in the cache. `--purge` also deletes the cached copy |
| `-c`  | `--change-version PKG VER` | Switch a package to a version (needs it in the cache or repo) |
| `-U`  | `--update PKG…` | Update the given packages |
| `-Ua` | `--update --all` | Update all non-system packages |
| `-Us` | `--update --system` | Update system packages |
| `-Uas`| `--update --all --system` | Update everything |
| `-b`  | `--build DIR/pkg.def` | Pack a laid-out folder into a package |
| `-f`  | `--find` | Search |
| `-q`  | `--query` | Package info |
| `-l`  | `--list` | List installed |
| `-o`  | `--owns` | Which package owns a file |
| `-y`  | `--refresh` | Refresh the repo index |
| `-C`  | `--clean` | Clean the cache |

**Output:** Map is the default progress view, Bars and Classic are options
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

## Packing: `pwpm -b ./bat/pkg.def`

Packs the folder pkg.def sits in (already laid out: pkg.def, its declared files, payload under `usr/`)
into `bat-0.25.0-1-x86_64.pkg.tar.zst`.

1. Read pkg.def and check it with the same strict rules as install: a package that packs always installs.
2. Generate the file list (size, mode, sha256) under the name pkg.def declares; if one exists, verify it instead of overwriting.
3. Write the archive in a fixed order, every file owned by root, fixed timestamp: byte-identical output, no fakeroot needed.
4. Optional `--sign` writes a detached signature next to it.
