[![Build the image](https://github.com/Danathar/dakota-kde/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Danathar/dakota-kde/actions/workflows/build.yml)
[![Lint workflows](https://github.com/Danathar/dakota-kde/actions/workflows/actions-security.yml/badge.svg?branch=main)](https://github.com/Danathar/dakota-kde/actions/workflows/actions-security.yml)
[![Ask DeepWiki](https://img.shields.io/badge/Ask-DeepWiki-1f6feb)](https://deepwiki.com/Danathar/dakota-kde)
[![Maintenance assisted by Hivecommons Hive](https://img.shields.io/badge/maintenance%20assisted%20by-Hivecommons%20Hive-1f6feb)](https://github.com/hivecommons/hive)
[![ACMM L6 Autonomous](https://img.shields.io/badge/ACMM-L6%20Autonomous-2da44e)](#maintained-with-hive-acmm-l6)
[![AI assisted](https://img.shields.io/badge/AI-assisted-d29922)](#about-this-project)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue)](LICENSE)

# Dakota KDE

[Bluefin Dakota](https://github.com/projectbluefin/dakota) with KDE Plasma
instead of GNOME, built with [BuildStream](https://buildstream.build/), with
KDE set up the way [Aurora](https://getaurora.dev/) does it.

That is the goal, and it is not reached yet. The image has KDE Plasma with
Aurora's panel, look, programs and commands, the SDDM login screen and an
installer ISO. The parts that [docs/aurora.md](docs/aurora.md) lists as missing
are not finished.

> [!WARNING]
> **This is an experiment.** It tests how far a hive of AI agents can build and
> maintain an operating system image with very little human input. It may
> break. Try it in a virtual machine or on a computer you can wipe.

## Switch to the image

The image is published as `ghcr.io/danathar/dakota-kde:latest` by the
[Build the image](https://github.com/Danathar/dakota-kde/actions/workflows/build.yml)
workflow.

Dakota does not support switching to it from another system. Computers that run
Bluefin, Aurora, Bazzite or anything else need a clean install from the
[installer ISO](docs/iso.md), which erases the disk.

On a computer that already runs Dakota:

```sh
sudo bootc switch ghcr.io/danathar/dakota-kde:latest
sudo systemctl reboot
```

Updates then come from this image. To go back to the system you had before the
last change:

```sh
sudo bootc rollback
sudo systemctl reboot
```

The installer ISO asks for the first account and installs to an empty disk. It
is new and has only been tested in virtual machines.

## ZFS

The image has [OpenZFS](https://openzfs.org/) built in. `zpool` and `zfs` work
with nothing to install. To use a pool that you already have, import it once:

```sh
sudo zpool import <pool>
```

From then on it is imported and mounted every time the computer starts. Nothing
in the image runs `zpool upgrade`, so another system can still use the pool.

The top of the file system is read-only here, so a pool that belongs at `/tank`
is mounted at `/var/mnt/tank` instead, from the next start. `zpool import` and
`zpool create` say that they cannot create `/tank`, but the pool is there. For a
new pool, choose the place yourself: `sudo zpool create -m /var/mnt/tank tank
<disk>`.

Starting the computer itself from ZFS is not supported.

## How it is built

Most of the image is Dakota's and downloads from Dakota's public cache, so only
this project's own elements and the image assembly are built here. The image is
rebuilt every day from the Dakota commit pinned in
[`elements/dakota.bst`](elements/dakota.bst). The KDE build is pinned the same
way in [`elements/kde.bst`](elements/kde.bst), and Plasma itself is pinned to
[a KDE release](docs/reference.md#where-plasma-comes-from). Weekly workflows
propose moving each pin in a pull request, and newer versions, including
security fixes, arrive only when it is merged. See the
[reference](docs/reference.md) for building on your own computer and for the
workflows.

## Project status

**Experimental.** What the automatic checks on `main` prove today:

- The workflow files pass a security lint.
- On a pull request, the BuildStream files are linted, the scripts are checked
  with ShellCheck, and the build is estimated.
- On a pull request that can change the image, the proposed image is built,
  checked with `bootc container lint`, installed to a virtual disk and booted in
  QEMU ([`scripts/boot-test.py`](scripts/boot-test.py)). The boot must reach the
  display manager, show a greeter and get a network. The login screen must be
  SDDM, GNOME Shell must be absent, the Dolphin file manager must run, Plasma
  must be a released version and not a development one, and a Plasma session must
  keep running with the administrator password prompt in it. A new user must get this image's theme, panel and start menu favourites.
  Kate, KSystemLog, fish and the Plasma browser integration must be there,
  without its module for Flathub browsers, browsers must start the integration
  program without arguments,
  `ujust` must list this image's commands, and no file may link to Aurora
  ([details](docs/aurora.md#how-it-is-checked)).
- After a change reaches `main`, the image is built, linted, installed and booted
  the same way, then pushed and signed. A change that cannot affect the image
  or its boot check does not start that build.
- In both cases a ZFS pool is made on a second virtual disk. After a restart it
  must be imported and mounted, with its data intact.

What they do not prove:

- That the installer ISO can install the image from a pull request. The ISO is
  tested with the image that `main` published.
- That each KDE program and setting works. The boot test checks the main
  settings and that some programs are present. It does not type a password into
  the prompt, open a folder in the file manager, wait for the Flathub installs
  or run `ujust` commands.

## About this project

> **Note:** This project is made with directed AI. Do not assume that a person
> has read or tested what is in it. Bear that in mind before you rely on it.

## Maintained with Hive (ACMM L6)

> [!NOTE]
> **This repository's Hive runs at ACMM L6 (Autonomous).** Maintenance here is
> assisted by [Hivecommons Hive](https://github.com/hivecommons/hive), which
> orchestrates AI agents that file issues and open pull requests.

The ruleset on `main` accepts changes only through a pull request, and requires
a check named `Image gate` to pass. It does not require an approving review.
`Image gate` passes when the proposed image built and booted, or when the change
cannot affect the image.

Learn more: [Hive](https://github.com/hivecommons/hive) ·
[Hive Hub](https://hive.kubestellar.io) ·
[ACMM levels](https://github.com/hivecommons/hive/blob/v4/README.md#acmm-levels) ·
[full ACMM policy matrix](https://github.com/hivecommons/hive/blob/v4/src/docs/acmm-policy-matrix.md)

## Credits

- [Bluefin Dakota](https://github.com/projectbluefin/dakota), the system this
  image is based on.
- [tuna-os/bst-image-template](https://github.com/tuna-os/bst-image-template),
  the template this repository was made from.
- [Tromso](https://github.com/tuna-os/tromso), the source of the KDE Plasma
  build that this project uses.
- [KDE](https://kde.org/), who make Plasma. Its releases come from them.
- [Aurora](https://getaurora.dev/), whose KDE setup this project follows. The
  settings and commands adapted from it are listed in
  [the notice](files/aurora-setup/usr/share/licenses/aurora-common/NOTICE).

This project is not affiliated with or endorsed by any of them.

Questions or bugs:
[open an issue](https://github.com/Danathar/dakota-kde/issues).

## License

This project is distributed under the
[GNU General Public License v3.0](LICENSE).

It was made from
[tuna-os/bst-image-template](https://github.com/tuna-os/bst-image-template),
which is MIT licensed. The build definitions, scripts, workflows, tests,
examples and documentation that came from the template, including the files in
`elements/oci/` adapted from
[Bluefin Dakota](https://github.com/projectbluefin/dakota), remain available
under the MIT license. The original notice is kept in
[LICENSE.MIT](LICENSE.MIT).

The files adapted from [Aurora](https://github.com/get-aurora-dev/common) are
under the Apache License 2.0. The
[license](files/aurora-setup/usr/share/licenses/aurora-common/LICENSE) and
[notice](files/aurora-setup/usr/share/licenses/aurora-common/NOTICE) are also in
the image, in `/usr/share/licenses/aurora-common`.

The combined work, the template together with this project's changes and
additions, is distributed under GPL-3.0. The software inside the built image
(Bluefin Dakota, its desktop and every other package) keeps its own licenses.
