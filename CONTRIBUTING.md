# Contributing

This repository builds a bootc image from Bluefin (Dakota) with BuildStream.
It started as a copy of an image template, so parts of `README.md` and
`docs/` still describe the template.

## Build

You only need this to build on your own computer. It takes podman, `just`,
about 80 GB of free disk and sudo. See
[docs/reference.md](docs/reference.md#building-on-your-own-computer).

```sh
just check-cache    # what you would build; everything else downloads
just build          # build and load the image
just chunkify       # optional
just lint           # bootc container lint
```

`just` on its own lists every recipe.

## Test

The tests are shell scripts in `tests/`. Run the ones that cover what you
changed, for example:

```sh
tests/setup.test.sh
```

There is no single command that runs them all, and no coverage measurement.

## Submit a change

Open a pull request against `main`. The `protect main` ruleset requires a
pull request and a status check named `Image gate`. No workflow on `main`
reports that check yet.

These workflows run on pull requests:

- `pull-request.yml`: lints the `.bst` files, comments with a build estimate,
  runs shellcheck on `scripts/` and `tests/`, and loads each desktop example.
- `actions-security.yml`: runs zizmor on the workflows.
- `e2e.yml`: runs the script tests listed in that file, then installs and
  boots an ISO of the image published from `main` (not of your change).
