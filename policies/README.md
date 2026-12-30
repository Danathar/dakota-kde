# Policies

**No policy engine reads this directory, and this file enforces nothing.**
There are no OPA, Conftest or Kyverno rules in this repository. This page
only lists checks that already exist and where each one is defined.

## Before a change reaches `main`

The `protect main` ruleset (a GitHub repository setting, as read on
2026-12-30) requires a pull request with 0 approving reviews and a status
check named `Image gate`, and blocks deleting or force pushing `main`. The
`Image gate` job is defined in `.github/workflows/build.yml`. On a pull
request that can change the image, it passes only if the image built,
installed to a virtual disk and booted (`scripts/boot-test.py`). On other
pull requests it passes without a build.

The workflows below also run on every pull request. The ruleset does not
require their checks by name.

| Check | Defined in |
| --- | --- |
| Lint of `.bst` files in `elements/custom` and `elements/oci` | `.github/workflows/pull-request.yml` |
| Shellcheck of `scripts/` and `tests/`, and loading each desktop example | `.github/workflows/pull-request.yml` |
| Security lint of the workflows (zizmor) | `.github/workflows/actions-security.yml` |
| Script tests | `.github/workflows/e2e.yml` |

## When the image is built

`.github/workflows/build.yml` runs `bootc container lint` before it pushes
the image, and signs the pushed image.

## On installed computers

`elements/custom/signing.bst` can add a signature rule to the image's
`/etc/containers/policy.json`. It is optional and not turned on here. See
[docs/signing.md](../docs/signing.md).
