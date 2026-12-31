# Risk tiers

This repository has **no risk tiers**. No label, check or workflow sorts a
change by risk or size, and the GitHub ruleset gives no change its own merge
requirement. The Hive automation that handles pull requests here does treat
one path differently: it leaves a change to `.github/CODEOWNERS` for a person
to merge, and labels it `needs-owner-merge`. This page records what applies
today and enforces nothing.

## Rules for `main`

The `protect main` ruleset, as of 2026-12-30, applies to every change:

- A pull request is required. It needs 0 approving reviews, and code owner
  review is not required.
- New commits dismiss earlier approvals.
- GitHub's "require extra approval for unattributed changes" setting is on.
- The `Image gate` status check is required. `Build the image` reports it:
  it passes when the pull request's image was built and booted, or when the
  pull request cannot change the image.
- Deleting `main` and force pushing to it are blocked.

## What differs by path

Only which workflows run. This is not a ranking, and apart from `Image gate`
the ruleset requires none of them.

| Change | What runs |
| --- | --- |
| Any pull request | `Check a pull request`, `actions-security`, `End-to-end screenshots` (script tests only), `Build the image` (reports `Image gate`) |
| Pull request touching `elements/`, `files/`, `patches/`, `include/`, `plugins/`, `project.conf`, `buildstream-ci.conf`, `Justfile`, `scripts/boot-test.py`, `scripts/e2e-install.py` or `build.yml` | `Build the image` also builds the image and boots it. The image is not published, but a pull request from a branch in this repository can still write build caches to GHCR |
| Pull request touching `scripts/update-test.sh`, `scripts/boot-test.py`, `scripts/e2e-install.py` or `update-test.yml` | `Update an installed system` also updates an older published image in a virtual machine. It does not test the pull request's own image |
| Pull request touching `layered/`, `elements/layered/`, `elements/custom/`, `files/custom/` or `build-layered.yml` | nothing from `Build the layered image`, which is switched off. Paths under `elements/` and `files/` still get the image build in the row above |
| Push to `main` touching anything other than `.md` files | `Build the image`, which publishes the image |
| Push to `main` touching the layered paths above | nothing from `Build the layered image`, which is switched off, so `:layered` is not published |

`End-to-end screenshots` installs the published image only when started by
hand. On a pull request it runs the script tests.

`Build the layered image` is disabled in the repository's Actions settings
(as of 2026-12-30). If it is enabled again, it builds on those pull requests
without pushing, and publishes `:layered` on those pushes to `main`.

Computers that follow the image update from what `main` publishes.
