# Review rubric

What to check on a pull request. This repository has no contributing guide, so
the list comes from the workflows, the README and the
[reference](reference.md).

## CI

The files in `.github/workflows/` say which checks run on a pull request and
what each one does. Read them with the **Checks** tab.

- **Check a pull request**: `.bst` lint, build estimate, shellcheck of
  `scripts/` and `tests/`, and `bst show` of the desktop examples.
- **End-to-end screenshots**: script tests. Where it also installs an image,
  that is the image `main` published, not the pull request's.
- **actions-security**: zizmor on the workflows.
- **Build the layered image**: only when the layer or its files change.

Before relying on green checks, confirm that one of them built the image with
the change: look for a **Build the image** run on the pull request and see
which of its jobs ran. The DDI workflow runs only by hand.

## Reading the change

- The build estimate comment lists only the elements you expect to build.
  Many Dakota elements in it means the cache keys changed
  ([why](reference.md#keeping-the-cache-working)).
- `elements/dakota.bst` still points at a Dakota commit with a green build.
  It was not moved with `bst source track`.
- `elements/oci/` is left alone unless the change is about image assembly.
- The `BST2_IMAGE` pins in the `Justfile` and the workflows stay equal, and
  so do the bst-ci commit pins.
- GitHub Actions are pinned by commit SHA.
- No private key (`cosign.key`) or token is committed.
- A change to a script comes with a matching change in `tests/`. A new test is
  also added to a workflow, because CI runs tests by name.
- Docs still match the commands and workflows they describe.
