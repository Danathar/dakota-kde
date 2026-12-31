# Review rubric

What to check on a pull request. The list comes from the
[contributing guide](../CONTRIBUTING.md), the workflows, the README and the
[reference](reference.md).

## CI

The files in `.github/workflows/` say which checks run on a pull request and
what each one does. Read them with the **Checks** tab.

- **Build the image**: `Image gate` is the one required check. It passes when
  the image built and booted, or when the change cannot affect the image.
- **Check a pull request**: `.bst` lint, build estimate, shellcheck of
  `scripts/` and `tests/`, and `bst show` of the desktop examples.
- **End-to-end screenshots**: only the script tests run on a pull request.
- **actions-security**: zizmor on the workflows.
- **Build the layered image**: switched off in the repository's Actions settings
  (as of 2026-12-30), so it does not run.

A green `Image gate` does not always mean an image was built. In the **Build
the image** run, check whether the `build_final` job ran or was skipped. The
DDI workflow (**Build and boot the DDI example**) is also switched off.

## Reading the change

- The build estimate comment lists only the elements you expect to build.
  Many Dakota elements in it means the cache keys changed
  ([why](reference.md#keeping-the-cache-working)).
- `elements/dakota.bst` still points at a Dakota commit with a green build.
  It was not moved with `bst source track`.
- `elements/kde.bst` still points at a Tromso commit with a green build.
- `elements/oci/` is left alone unless the change is about image assembly.
- The `BST2_IMAGE` pins in the `Justfile` and the workflows stay equal, and
  so do the bst-ci commit pins.
- GitHub Actions are pinned by commit SHA.
- No private key (`cosign.key`) or token is committed.
- A change to a script comes with a matching change in `tests/`. A new test is
  also added to a workflow, because CI runs tests by name.
- Docs still match the commands and workflows they describe.
