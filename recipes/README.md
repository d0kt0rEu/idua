# Recipes

One folder per package, two files:

- `recipe.toml` — name, version, sources, checksums, dependencies, triggers, `system = true/false`
- `build.sh` — shell functions `build()` and `package()`

pwpm reads the TOML directly (shell runs only to build, never to read metadata), downloads and checks
the sources, runs the functions as a normal user in a clean folder, writes `pkg.def` from the TOML,
then calls `pwpm -b`.

LFS chapter 8 packages land here first, one by one, as we build them.

## For now

pwpm doesn't build recipes yet; two scripts do its job:

- `scripts/fetch-sources.sh [name...]` (on Arch, with sudo) downloads each `[[source]]` into
  `/mnt/lfs/sources` and checks it: `sha256` if the recipe has one, else `md5` (BLFS publishes those;
  the script then prints the sha256 to add), else nothing (files that change, like Mozilla's certdata).
  A source can list `mirrors = [...]`, tried in order when `url` fails.
- `scripts/install-recipe.sh <name>` (as root, in the chroot or on Idua) checks the sources again, runs
  `build()` and `package()` from `build.sh` (each in the same empty work folder, with `$srcdir`,
  `$pkgdir`, `$SOURCES`, `$pkgname`, `$pkgver`), packs `$pkgdir` with `pack()` from `ch8.sh` (merged
  /usr, stripping, `/etc` files as configs, setuid declared), installs it, and runs `post_install()` if
  `build.sh` has one.

`recipe.toml` today: `[package]` name, version, release, license; `[depends] runtime = [...]` (must be
installed first); `[[source]]` url + sha256/md5; `[options] strip = false` where stripping would break
files (firmware). Keep each key on one line.

A recipe made only of files keeps them in `files/` (see `idua-base`). Dotfiles are stored without their
dot and renamed in `package()`.

## CI (later)

Every push builds the changed recipes, in dependency order, inside a container of Idua's own base system
on GitHub Actions; pull requests build but publish nothing. Packages are signed with a repo key in
GitHub Secrets and published as release assets (`core`, `extra`), keeping the current and one previous version.
