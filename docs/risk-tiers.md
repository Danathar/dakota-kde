# Risk tiers

This repository has **no risk tiers**. No label, check or workflow sorts a
change by risk or size, and no change has its own merge requirement. This
page records what applies today and enforces nothing.

## Rules for `main`

The `protect main` ruleset, as of 2026-12-30, applies to every change:

- A pull request is required. It needs 0 approving reviews, and code owner
  review is not required.
- New commits dismiss earlier approvals.
- GitHub's "require extra approval for unattributed changes" setting is on.
- The `Image gate` status check is required. No workflow on `main` reports
  it yet.
- Deleting `main` and force pushing to it are blocked.

## What differs by path

Only which workflows run. This is not a ranking, and apart from `Image gate`
the ruleset requires none of them.

| Change | What runs |
| --- | --- |
| Any pull request | `Check a pull request`, `actions-security`, `End-to-end screenshots` |
| Pull request touching `layered/`, `elements/layered/`, `elements/custom/`, `files/custom/` or `build-layered.yml` | also `Build the layered image` (no push) |
| Push to `main` touching anything other than `.md` files | `Build the image`, which publishes the image |
| Push to `main` touching the layered paths above | `Build the layered image`, which publishes `:layered` |

`End-to-end screenshots` tests the published image, not the pull request's
([e2e.md](e2e.md)).

Computers that follow the image update from what `main` publishes.
