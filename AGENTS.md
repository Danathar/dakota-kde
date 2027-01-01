# Agent instructions

A bootc image built with BuildStream on top of Bluefin (Dakota). The aim is
KDE Plasma in place of GNOME; check `elements/` for how far that has got.

## Layout

- `elements/dakota.bst`: the junction, pinned to one Dakota commit.
- `elements/custom/`: what this image adds. `deps.bst` lists it.
- `elements/oci/`: image assembly adapted from Dakota. Leave it alone unless
  the task is about it.
- `files/custom/`: files copied into the image at the same path.
- `iso/`: what makes Dakota's live ISO a KDE one (`docs/iso.md`).
- `examples/desktops/`: desktop examples from the template.
- `scripts/`, `tests/`: helper scripts and their shell tests.

## Build and test

`CONTRIBUTING.md` lists the commands and the pull request workflows.

## Conventions

- Keep Bluefin's cache keys unchanged where possible. Changing a Dakota
  option, or adding a junction or patch for gnome-build-meta or
  freedesktop-sdk, rebuilds almost everything.
- Do not run `bst source track dakota.bst`. Use `just update-dakota`.
- Move `elements/kde.bst` with `just update-kde`: it picks a commit whose own
  build passed.
- Keep the BuildStream container pin the same in `Justfile` and in the
  `build.yml`, `build-iso.yml` and `pull-request.yml` workflows.
- Keep the bst-ci commit the same in `Justfile` and the workflows.
  Renovate moves it; by hand, `just update-bst-ci`.
- GitHub Actions are pinned by commit SHA.
- The kernel stays on 7.3 and OpenZFS on a release that supports it. Move both
  with `just update-kernel` (`include/kernel.yml`).
- Never commit a private signing key (`docs/signing.md`).
