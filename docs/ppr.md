# ppr: pwpm's package repository

The online package repo for [Idua Linux](https://github.com/d0kt0rEu/idua), installed from with
[pwpm](https://github.com/d0kt0rEu/idua/tree/main/pwpm):

```bash
pwpm -i curl      # curl, and whatever it needs that isn't installed
pwpm -U           # everything installed that the repo has newer
pwpm -f ssh       # search
pwpm -q git       # versions, license, dependencies
```

## What's where

| | |
|---|---|
| `x86_64/index.toml` | every package: version, dependencies, size, sha256. Signed. |
| release [`x86_64`](https://github.com/d0kt0rEu/ppr/releases/tag/x86_64) | the package files (`name-version-release-x86_64.pkg.tar.zst`) |

Package files are release assets, not git files: they'd make every clone of this repo carry
every version of every package forever. Anyone can download them without a GitHub account.

## Why you can trust a download

- The index's first line is an ed25519 signature over the rest of it. pwpm checks it against
  `/usr/share/pwpm/keys/ppr.pub` (shipped in idua-base) and refuses an index that doesn't match.
- The index names every package's exact size and sha256, and pwpm checks both while
  downloading. A file that differs by one byte is refused, wherever it came from.
- The index says when it was made; pwpm never replaces the index it has with an older one.

The secret key never leaves the machine that publishes, and isn't in any repo.

## Publishing (for the maintainer)

On the build machine (Arch, with the LFS partition mounted), as yourself:

```bash
~/idua/scripts/publish.sh --setup        # once: key, checkout of ppr, the release
~/idua/scripts/publish.sh curl git       # newest builds from /mnt/lfs/sources/packages
```

It recompresses each package at zstd level 19, uploads it to the release, then signs a new
index listing everything in the release and pushes it here. A build is published once: to
publish a new build of the same version, raise its `release`.

## License

The index and the scripts here are GPL-3.0-or-later. Each package keeps its own license,
named in the index (`license = ...`).
