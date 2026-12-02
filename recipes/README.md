# Recipes

One folder per package, two files:

- `recipe.toml` — name, version, sources, checksums, dependencies, triggers, `system = true/false`
- `build.sh` — shell functions `build()` and `package()`

pwpm reads the TOML directly (shell runs only to build, never to read metadata), downloads and checks
the sources, runs the functions as a normal user in a clean folder, writes `pkg.def` from the TOML,
then calls `pwpm -b`.

LFS chapter 8 packages land here first, one by one, as we build them.
A future importer maps a PKGBUILD's variables to `recipe.toml` and copies its functions into `build.sh`.

## CI (later)

Every push builds the changed recipes, in dependency order, inside a container of Idua's own base system
on GitHub Actions; pull requests build but publish nothing. Packages are signed with a repo key in
GitHub Secrets and published as release assets (`core`, `extra`), keeping the current and one previous version.
