# How ppr fills itself

Recipes go in `recipes/`; packages come out in [ppr](https://github.com/d0kt0rEu/ppr) without anyone
building them by hand.

```
tools/blfs2recipe.py ──► recipes/<name>/ ──► GitHub Actions (ppr.yml) ──► ppr
   (BLFS book source)     (+ hand-written)     scripts/ppr-build.sh         scripts/publish.sh
                                               your PC, for heavy ones
```

## Recipes

- **From BLFS**: `tools/blfs2recipe.py --blfs ~/blfs --out recipes tools/wanted.txt` drafts a recipe for
  every page in `tools/wanted.txt` and every package they require (their Recommended ones too).
  The BLFS book source is `git clone --depth 1 --branch r13.1 https://github.com/lfs-book/blfs`.
  It doesn't touch recipes that already exist (they may have been edited since), unless `--force`.
  A draft says so in its first lines, and marks with `# TODO:` what it couldn't convert.
- **By hand**, for what BLFS doesn't have (tmux, ripgrep, Flatpak, Go...): same format.
- Add to ppr: add the BLFS page id to `tools/wanted.txt` and run the generator, or write the recipe;
  commit and push. That's all.

Options a recipe can set (`[options]`): `heavy = true` (built on your PC, not GitHub),
`network = true` (its build downloads locked dependencies: cargo, go), `strip = false`.

## Builds

`scripts/ppr-build.sh` builds every recipe that ppr doesn't have at its version, dependencies first,
each in a clean system: an overlay over a `base-devel` system from ppr, plus the recipe's dependencies
(from ppr, or built earlier in the same run). No network unless the recipe asks. After each build it
checks that nothing landed outside the package (an install that ignored `DESTDIR`).

- **GitHub Actions** (`.github/workflows/ppr.yml`): on every push that changes recipes, and daily.
  Builds everything not marked heavy, up to ~5 hours per run, publishes it, and starts another run
  if work is left. Failed builds turn the run red; their logs are in the run's "logs" artifact.
- **Your PC**, for the heavy ones: `sudo ~/idua/scripts/ppr-build.sh --heavy`, then
  `~/idua/scripts/publish.sh /var/tmp/ppr-build/out/*.pkg.tar.zst`.

## Publishing

`scripts/publish.sh` uploads packages to ppr's `x86_64` release and signs a new index: the current
index plus the new packages (`pwpm --index --merge`), so nothing has to hold a copy of the whole repo.
Two publishers at once (GitHub and you) are fine: the second one signs again on top of the first.

## Setting up GitHub Actions (once)

In the idua repository, Settings → Secrets and variables → Actions, two secrets:

| Secret | What |
|---|---|
| `PPR_SIGNING_KEY` | ppr's signing key: `gh secret set PPR_SIGNING_KEY -R d0kt0rEu/idua < ~/.config/pwpm/ppr.key` |
| `PPR_TOKEN` | a fine-grained token (github.com/settings/personal-access-tokens/new): repository access *only* `d0kt0rEu/ppr`, permission *Contents: Read and write*. Then `gh secret set PPR_TOKEN -R d0kt0rEu/idua` and paste it |

The key as a secret means anyone who controls the idua repository's Actions can sign packages: keep
2FA on the GitHub account, and don't give others write access to idua's workflows.

Builds start from `base-devel` in ppr, so the base (chapter 8, repacked with install scripts) and
`base-devel` itself have to be published first, from your PC.
