# Reference

The details the [quick start](../README.md) leaves out.

- [How it works](#how-it-works)
- [Files](#files)
- [A program built from source](#a-program-built-from-source)
- [Building on your own computer](#building-on-your-own-computer)
- [Updates](#updates)
- [Keeping the cache working](#keeping-the-cache-working)
- [Where Plasma comes from](#where-plasma-comes-from)
- [The kernel and ZFS](#the-kernel-and-zfs)
- [Workflows](#workflows)
- [Troubleshooting](#troubleshooting)

## How it works

Bluefin comes in through one junction,
[`elements/dakota.bst`](../elements/dakota.bst), pinned to a Dakota commit
that Dakota's CI already built. So Dakota's elements download from Bluefin's
cache, and CI builds what this project adds, including the parts of KDE Plasma
that no cache has. In the estimate for the switch to KDE, that was 194 of
1,297 elements. The CI comes
from [tuna-os/bst-ci](https://github.com/tuna-os/bst-ci), the same pipeline
as tuna-os's [GNOME](https://github.com/tuna-os/ohio),
[XFCE](https://github.com/tuna-os/brussels) and
[KDE Plasma](https://github.com/tuna-os/tromso) images.

The system calls itself Dakota KDE
([`elements/custom/os-release.bst`](../elements/custom/os-release.bst)) and
updates from `ghcr.io/danathar/dakota-kde`. In a fork, change those names with
`scripts/setup.sh <owner> <image> "Pretty Name"` and commit the result.
The script rejects a title that the image files cannot hold, such as one
with quotes, `$` or `: `.

## Files

```
elements/
  dakota.bst              Bluefin, pinned to a Dakota commit with a green build
  kde.bst                 KDE, pinned to a Tromso commit with a green build
  custom/deps.bst         everything this image adds
  custom/desktop.bst      KDE Plasma with the SDDM login screen
  custom/aurora-setup.bst the Aurora-style settings (docs/aurora.md)
  custom/files.bst        copies files/custom/ into the image
  custom/os-release.bst   the image's name, URLs and update address
  custom/fastfetch.bst    example: a program built from source
  custom/linux-lts.bst    the kernel; its version is in include/kernel.yml
  custom/zfs.bst          the ZFS commands (zfs-modules.bst has the modules)
  custom/signing.bst      optional: computers check the owner's cosign key
  oci/                    image assembly, adapted from Dakota (leave it alone)
files/custom/             files for the image (/usr, /etc)
files/kde-config/         login screen and Plasma configuration
files/aurora-setup/       the Aurora-style settings and commands
patches/tromso/           puts a released Plasma in place of Tromso's, and adds
                          library dependencies that Tromso leaves out
iso/                      what makes the installer ISO a KDE one (docs/iso.md)
```

## A program built from source

1. Copy [`elements/custom/fastfetch.bst`](../elements/custom/fastfetch.bst)
   to `elements/custom/<name>.bst`, and change `url` and `track`.
2. Fill in `ref` (needs podman and just, see below):

   ```sh
   just bst source track custom/<name>.bst
   ```

3. Add `- custom/<name>.bst` to `elements/custom/deps.bst`.

`meson`, `cmake`, `autotools`, `make`, `pyproject` and `cargo` work as they
are. For another element kind, add it under `plugins:` in `project.conf`.

## Building on your own computer

You need podman and [just](https://github.com/casey/just), about 80 GB of
free disk, and sudo (bootc wants the image in root's podman store).

```sh
just check-cache    # what you'd build; everything else downloads
just build          # build and load localhost/dakota-kde:latest
just chunkify       # optional: one layer per component, for smaller updates
just lint           # bootc container lint
```

The first build downloads about 28 GB. `just` on its own lists every recipe.

## Updates

| What | When | Needs |
| --- | --- | --- |
| The image rebuilds | every day, and on every push to `main` that can change the image or its boot check | nothing |
| **Update Dakota** opens a pull request for the newest Bluefin, starts the build on it and turns on auto-merge | weekly | **Allow GitHub Actions to create and approve pull requests** (Settings → Actions → General), or a `BOT_TOKEN` secret. Also **Allow auto-merge** and a rule on `main` that requires `Image gate` (see below) |
| **Update KDE** does the same for the KDE libraries and programs: the newest [Tromso](https://github.com/tuna-os/tromso) commit whose own build passed | weekly, three days after Update Dakota | the same as Update Dakota |
| **Update Plasma** does the same for [Plasma itself](#where-plasma-comes-from): the newest release from KDE | weekly, the day after Update KDE | the same as Update Dakota |
| Renovate opens pull requests for the build tools (bst-ci and the BuildStream container), the GitHub Actions, and the runner and zizmor versions in the workflows. A major action update comes in its own pull request | weekly | the [Renovate app](https://github.com/apps/renovate) |

Each kind of update has one bot. The bots do not turn on
auto-merge: somebody merges their pull requests. A pull request from **Update
Dakota**, **Update KDE** or **Update Plasma** whose image does not build or boot
stays open with a failed `Image gate`.

Set up both **Allow auto-merge** (Settings → General) and the `Image gate`
rule before the first run of any of them. Without the rule,
the pull request can merge at once, before its image has built or booted. With
the rule but without **Allow auto-merge**, the run fails after it starts the
build.

`BOT_TOKEN` is a fine-grained token for this repository with **Actions**,
**Contents** and **Pull requests** set to read and write. It is optional. With
it, the other pull request checks also run on these pull requests.
By hand: `just update-dakota`, `just update-kde` and `just update-bst-ci` (all
need the `gh` tool), and `just update-plasma`.

> [!WARNING]
> Don't run `bst source track dakota.bst`. It can pick a Dakota commit that
> Dakota's CI hasn't built yet, and then you build all of Bluefin yourself.

## Keeping the cache working

Bluefin's elements only come from the cache while their cache keys match
Dakota's build. These change them:

- **An option changed from Dakota's default** (`gaming`, `x86_64_v3`, ...):
  almost everything rebuilds, which takes hours.
- **Your own junction or patches for gnome-build-meta or freedesktop-sdk:**
  the same.
- **An override in `elements/dakota.bst`:** the replaced element and
  everything above it rebuild. Near the top of the tree that's minutes. This
  project has seven: `custom/os-release.bst`, which rebuilds the boot layer
  and the stacks, and four that take out GNOME by putting
  `custom/no-gnome-shell.bst` or `custom/nothing.bst` in place of
  `core/meta-gnome-core-shell.bst` (from gnome-build-meta),
  `core/meta-gnome-core-apps.bst`, `bluefin/gnome-shell-extensions.bst` and
  `bluefin/nautilus-python.bst`. Only stacks depend on those four, so none of
  these five makes anything compile again. The other two put in
  [the kernel and ZFS](#the-kernel-and-zfs), which do compile here. The
  initramfs and the boot layer are then assembled again.

Elements you add in `custom/deps.bst` never change Bluefin's keys. Changes
to Bluefin itself belong in
[projectbluefin/dakota](https://github.com/projectbluefin/dakota).

## Where Plasma comes from

The build instructions for KDE come from Tromso, pinned in
[`elements/kde.bst`](../elements/kde.bst). Tromso builds Plasma itself from
early 6.7 development code, which KDE does not support. So
[`patches/tromso/plasma-release.patch`](../patches/tromso/plasma-release.patch)
changes those instructions to use the release tarballs from
[download.kde.org](https://download.kde.org/stable/plasma/). Every part of
Plasma, including the four built in `elements/custom/`, is from the same release.
The KDE Frameworks, Qt and the KDE programs stay as Tromso has them, except for
a few libraries that the release needs in a newer version or with more features.

[`patches/tromso/runtime-depends.patch`](../patches/tromso/runtime-depends.patch)
applies after it. Tromso lists many of the libraries that a KDE library links
against only as build dependencies, which BuildStream does not pass on. So
whatever used that library failed to link, as KWin did with KRunner and
plasma-workspace with Baloo. The patch lists them as runtime dependencies too,
outside libraries such as LMDB included. A link error that says a `.so` is
`needed by` another and `not found` means one more is missing.

`just update-plasma` moves all parts to the newest bug-fix release of the same
series, or to the next series when there is no newer one. It uses the checksums
that KDE publishes. **Update Plasma** does this every week, in a pull request
that merges itself once `Image gate` passes. A new series can need changes to the
patch by hand first. The boot check fails on a development version of Plasma.

If Tromso changes its Plasma files, the patch no longer applies and the build of
the **Update KDE** pull request fails. Either of the two patches can stop
applying, for example when Tromso changes a Frameworks file that
`runtime-depends.patch` also changes. Make that patch again on the new commit.

Once Tromso has a released Plasma of its own, remove `plasma-release.patch` and
its entry in `elements/kde.bst`. `runtime-depends.patch` applies only after it,
so redo the second patch too: its changes to `prison.bst` and `plasma-nm.bst` do
not apply to Tromso's own files. Drop an entry that Tromso declares by then. Then keep the four parts in `elements/custom/` on Tromso's
version. Last, remove `update-plasma.yml`, `scripts/update-plasma.sh` and
`tests/update-plasma.test.sh`, with the test's line in
`.github/workflows/e2e.yml` and the `update-plasma` recipe in the `Justfile`.

## The kernel and ZFS

The image has the 7.3 long-term kernel, built here with Dakota's own desktop
configuration, and OpenZFS built against it. Dakota's own kernel is 7.3 today,
but moves on to newer ones, which OpenZFS may not support yet.

[`include/kernel.yml`](../include/kernel.yml) holds both versions.
`just update-kernel` moves them to the newest 7.3 and 2.4 releases, and skips an
OpenZFS release that does not support 7.3. **Update the kernel and ZFS** does
the same every week, in a pull request that merges itself once `Image gate`
passes. It needs the same settings as **Update Dakota**. Moving to another
series is a change by hand.

The kernel modules are not signed, as in the rest of this image.

At startup the image imports the pools listed in `/etc/zfs/zpool.cache`, where
`zpool import` and `zpool create` put them. It does not search the disks for
other pools. A file system whose mount point needs a new directory directly
under `/` is mounted under `/var/mnt`
([`files/zfs/zfs-mount-readonly-root`](../files/zfs/zfs-mount-readonly-root)).

## Workflows

| Workflow | Runs on | Does |
| --- | --- | --- |
| `build.yml` | pull requests, pushes to main that can change the image or its boot check, daily, by hand | build, install to a virtual disk and boot it; on `main`, push to GHCR and sign. Its `Image gate` job passes when the image booted, or when a pull request can't change the image |
| `resume-build.yml` | after a failed build | run the failed jobs again, twice at most |
| `pull-request.yml` | pull requests | lint `.bst` files, comment with a build estimate |
| `build-iso.yml` | after a build on main, by hand | build the [installer ISO](iso.md), boot it, install from it and log in on the installed disk; kept as an Actions artifact for 14 days |
| `update-test.yml` | daily, pull requests that change the update test, by hand | install an older published image to a virtual disk, update it to `:latest`, restart and check it |
| `update-kernel.yml` | weekly, by hand | pull request for the newest 7.3 kernel and OpenZFS 2.4 release, set to merge itself like the next one |
| `update-dakota.yml` | weekly, by hand | pull request for the newest Bluefin, set to merge itself once `Image gate` passes, if `main` [requires it](#updates) |
| `update-kde.yml` | weekly, by hand | the same for the KDE libraries and programs |
| `update-plasma.yml` | weekly, by hand | the same for the newest [Plasma release](#where-plasma-comes-from) |

`build.yml` only builds elements that no public cache has, spread over
parallel jobs. It keeps each element it builds in GHCR as
`ghcr.io/danathar/dakota-kde/bst-cache-image:<key>`, and each job's cache as
`ghcr.io/danathar/dakota-kde/cache-image-*`.

A pull request from a branch of this repository, and a build started on any
branch but `main` (such as the ones `update-dakota.yml` and `update-kde.yml`
start), use `cache-image-pr-*` and `bst-cache-image-pr` instead, so a build of `main` never
restores what an unmerged change built. Such builds don't reuse `main`'s
caches, and `main` doesn't reuse theirs, even after the merge. A pull request
from a fork can't write packages, and reads `main`'s. This guards against
accidents only: someone with write access can change the workflow on their
branch.

## Troubleshooting

**`bootc switch` fails with `unauthorized` or `manifest unknown`.**
The image is private, or the first build hasn't finished. Check that **Build
the image** is green. If it warns that the image is private, open its link,
then **Package settings → Change visibility → Public**.

**The build fails at the push with `denied` or `403`.**
Your organization may limit what workflows can do. In **Settings → Actions
→ General → Workflow permissions**, select **Read and write permissions**.

**Update Dakota, Update KDE or Update Plasma fails with "Couldn't open the pull request".**
Tick **Allow GitHub Actions to create and approve pull requests** in
**Settings → Actions → General**, or add a `BOT_TOKEN` secret.

**CI builds for hours, or `just check-cache` lists hundreds of elements.**
A first build of KDE Plasma, or one after its pin in `elements/kde.bst` or its
release moves, can take this long and is normal. If Dakota's own elements are listed,
something changed Bluefin's cache keys. See
[Keeping the cache working](#keeping-the-cache-working).

**A local build fails with "Insufficient storage quota".**
BuildStream is out of disk space. The first build needs about 80 GB.

**A computer refuses an update: "A signature was required".**
[The owner's signing key](signing.md) is turned on and the image wasn't
signed with it. Check that the `COSIGN_PRIVATE_KEY` and `COSIGN_PASSWORD`
secrets match `files/signing/cosign.pub`.

**`scripts/setup.sh` can't take the names from the git remote.**
Pass them yourself: `scripts/setup.sh <owner> <image>`.
