# Contributing

This repository builds a bootc image from Bluefin (Dakota) with BuildStream.
It started as a copy of an image template, so parts of `docs/` still describe
the template.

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
pull request and a status check named `Image gate`.

These workflows run on pull requests:

- `build.yml`: reports `Image gate`. When a pull request touches `elements/`,
  `files/`, `project.conf`, the `Justfile` or another path listed in its
  `changes` job, it builds the image, installs it to a virtual disk and boots
  it. Otherwise the gate passes without a build.
- `pull-request.yml`: lints the `.bst` files, comments with a build estimate,
  runs shellcheck on `scripts/` and `tests/`, and loads each desktop example.
- `actions-security.yml`: runs zizmor on the workflows.
- `update-test.yml`: when a pull request changes the update test, updates an
  older published image in a virtual machine. It does not test the pull
  request's own image.
- `e2e.yml`: runs the script tests listed in that file. The ISO install and
  boot run only when the workflow is started by hand.
- `build-layered.yml`: switched off in the repository's Actions settings (as of
  2026-12-30), so it does not run.
