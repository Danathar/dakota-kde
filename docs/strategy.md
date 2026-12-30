# Strategy

## What this repository is

A Linux image built with BuildStream on top of Bluefin (Dakota), published to
`ghcr.io/danathar/dakota-kde`. The repository holds only its own changes; the
rest comes from Bluefin's public cache. See the [README](../README.md).

## Where it stands

- The repository was set up from an image template.
- Despite the name, `elements/custom/deps.bst` does not add KDE Plasma today.
  A KDE example is in `examples/desktops/kde/`; [desktops](desktops.md)
  describes the examples.

## Principles the repository already follows

- Stay on Bluefin's cache: keep its options and pin a commit with a green
  build ([why](reference.md#keeping-the-cache-working)).
- Take updates through pull requests (Dakota, bst-ci, GitHub Actions).
- Sign every published image.

## Roadmap

No roadmap, milestones or target dates are written down. Planned work is what
is open in the repository's issues.
