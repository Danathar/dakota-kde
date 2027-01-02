# Agent instructions

Dakota KDE: a bootc image built with BuildStream on top of Bluefin (Dakota),
with KDE Plasma in place of GNOME.

## Layout

- `elements/dakota.bst`: the junction, pinned to one Dakota commit.
- `elements/kde.bst`: KDE, pinned to one Tromso commit.
- `patches/tromso/`: puts KDE's released Plasma in place of Tromso's, and
  declares library dependencies that Tromso leaves out.
- `elements/custom/`: what this image adds. `deps.bst` lists it.
- `elements/oci/`: image assembly adapted from Dakota. Leave it alone unless
  the task is about it.
- `include/kernel.yml`: the kernel and OpenZFS versions.
- `files/`: files that elements copy into the image.
- `iso/`: what makes Dakota's live ISO a KDE one (`docs/iso.md`).
- `scripts/`, `tests/`: helper scripts and their shell tests.
- `docs/`: guides. Every `##` and `###` heading needs a row in
  `docs/section-map.txt`.

## Staying on Dakota's cache

Most of the image downloads from Dakota's public cache, which works only while
Dakota's elements keep the cache keys that Dakota's own build gave them.

- `elements/dakota.bst` names a Dakota commit whose build passed. Move it with
  `just update-dakota`, never with `bst source track dakota.bst`.
- Changing a Dakota option, or adding a junction or patch for gnome-build-meta
  or freedesktop-sdk, rebuilds almost everything.
- An override in `elements/dakota.bst` rebuilds the replaced element and
  everything above it. Add one only when nothing lighter works.
- Elements added through `elements/custom/deps.bst` change no Dakota key.

`docs/reference.md` has the details under "Keeping the cache working".

## What `Image gate` checks

`Image gate` (in `.github/workflows/build.yml`) is the one required check. On a
pull request that can change the image, it passes only if the image builds,
passes `bootc container lint`, installs to a virtual disk and boots, and
`scripts/boot-test.py` finds the desktop and ZFS working. On any other pull
request it passes without a build. Never weaken it. It does not test the
installer ISO or updating an installed system.

## Build and test

`CONTRIBUTING.md` lists the commands and the pull request workflows.

## Conventions

- Never file issues, pull requests or comments in other projects, such as
  Dakota, Tromso, Aurora or bst-ci. Record a problem there in an issue in this
  repository.
- Move `elements/kde.bst` with `just update-kde`: it picks a commit whose own
  build passed.
- Move Plasma with `just update-plasma`. All its parts stay on one release, never
  a development version.
- Keep the BuildStream container pin the same in `Justfile` and in the
  `build.yml`, `build-iso.yml` and `pull-request.yml` workflows.
- Keep the bst-ci commit the same in `Justfile` and the workflows.
  Renovate moves it; by hand, `just update-bst-ci`.
- GitHub Actions are pinned by commit SHA.
- The kernel stays on 7.3 and OpenZFS on a release that supports it. Move both
  with `just update-kernel`.
- Never commit a private signing key (`docs/signing.md`).
