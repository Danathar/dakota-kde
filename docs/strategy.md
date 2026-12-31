# Strategy

## What this repository is

A Linux image built with BuildStream on top of Bluefin (Dakota), published to
`ghcr.io/danathar/dakota-kde`. The repository holds only its own changes; the
rest comes from Bluefin's public cache. See the [README](../README.md).

## Goal

Dakota with KDE Plasma instead of GNOME, set up the way
[Aurora](https://getaurora.dev/) does it. The work is tracked in
[#5](https://github.com/Danathar/dakota-kde/issues/5) (the switch to Plasma)
and [#8](https://github.com/Danathar/dakota-kde/issues/8) (the Aurora-style
setup).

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

There are no milestones or target dates. This is the suggested order. Each issue
says what done means and whether it is still open.

1. [#5](https://github.com/Danathar/dakota-kde/issues/5): replace GNOME with
   KDE Plasma. Steps 3 to 8 build on it.
2. [#62](https://github.com/Danathar/dakota-kde/issues/62): test every day that
   an installed system can update. It does not depend on #5, so it can be done
   at the same time.
3. [#6](https://github.com/Danathar/dakota-kde/issues/6): make the installer
   work with KDE. Until then, only a computer that already runs Dakota has a
   supported way to get the KDE image.
4. [#54](https://github.com/Danathar/dakota-kde/issues/54): add the
   administrator password prompt and a file manager.
5. [#49](https://github.com/Danathar/dakota-kde/issues/49): bring in KDE updates
   automatically. Until then, KDE fixes arrive only when somebody moves the pin.
6. [#32](https://github.com/Danathar/dakota-kde/issues/32): build in ZFS, on the
   long-term kernel.
7. [#8](https://github.com/Danathar/dakota-kde/issues/8): set KDE up the way
   Aurora does. This is the last part of the goal above.
8. [#7](https://github.com/Danathar/dakota-kde/issues/7): remove what is left of
   the template and finish this project's own guides.

The reasoning: people need a way to install the image and to update it safely
before it gains features. The kernel change comes before the Aurora setup
because it is the riskier of the two, and problems are easier to trace while the
desktop is still plain. Work can overlap where the issues allow it.
