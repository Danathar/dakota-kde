# Strategy

## What this repository is

A Linux image built with BuildStream on top of Bluefin (Dakota), published to
`ghcr.io/danathar/dakota-kde`. The repository holds only its own changes; the
rest comes from Bluefin's public cache. See the [README](../README.md).

## Goal

Dakota with KDE Plasma instead of GNOME, set up the way
[Aurora](https://getaurora.dev/) does it. The Aurora-style setup is
tracked in [#8](https://github.com/Danathar/dakota-kde/issues/8).

## Where it stands

- `elements/custom/deps.bst` adds KDE Plasma with the SDDM login screen, and
  the [Aurora-style setup](aurora.md).
- The [installer ISO](iso.md) starts a KDE Plasma live session.

## Principles the repository already follows

- Stay on Bluefin's cache: keep its options and pin a commit with a green
  build ([why](reference.md#keeping-the-cache-working)).
- Take updates through pull requests (Dakota, KDE Plasma, bst-ci,
  GitHub Actions).
- Sign every published image.

## Roadmap

No roadmap, milestones or target dates are written down. Planned work is what
is open in the repository's issues.
