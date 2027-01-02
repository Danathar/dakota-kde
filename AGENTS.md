# Agent instructions

Dakota KDE: a bootc image built with BuildStream on top of Bluefin (Dakota),
with KDE Plasma in place of GNOME.

## Layout

- `elements/dakota.bst`: the junction, pinned to one Dakota commit.
- `elements/kde.bst`: KDE Plasma, pinned to one Tromso commit.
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
- Keep the BuildStream container pin the same in `Justfile` and in the
  `build.yml`, `build-iso.yml` and `pull-request.yml` workflows.
- Keep the bst-ci commit the same in `Justfile` and the workflows.
  Renovate moves it; by hand, `just update-bst-ci`.
- GitHub Actions are pinned by commit SHA.
- The kernel stays on 7.3 and OpenZFS on a release that supports it. Move both
  with `just update-kernel`.
- Never commit a private signing key (`docs/signing.md`).

## Owner's standing decisions

The owner has already decided the cases below. Do not park them on
`stage/045-needs-decision` and do not ask the owner again. Decide, write
`Decision taken by hive: per AGENTS.md "Owner's standing decisions" (<case>)`
in the issue or pull request body, and do the work. Review and merge rules
still apply to the pull request; this section only removes the question.

- **Adding or widening a check.** A gate proposal, or a gap in an existing
  check, where the change only adds a check or makes an existing one catch
  more (a policy pattern, a test, a lint rule, a read-only CI step). It must
  need no new permission, secret or token scope. Take your own
  recommendation. Between options, pick the stricter one that still passes
  the current tree, and fix any existing hits in the same pull request.
  This holds even when the narrower behavior is written down or pinned by a
  test (a README sentence, a code comment, a "passes by design" test row, a
  note such as "a human edits this file"): turning a documented pass into a
  hit is widening, not overturning an owner decision. Only adding an
  allow-list entry or exception, removing a rule, or narrowing a match is
  loosening.
- **Repeating an earlier decision.** A change the owner already approved in
  another `Danathar/*` repository: the same check, the same workflow fix, the
  same signature or record-line rollout. It is approved here too. Link the
  earlier issue or pull request.
- **Routine updates.** Patch and minor updates of GitHub Actions and
  dependencies, digest and SHA pin updates included, with green CI.
  A major update counts too when another `Danathar/*` repository already
  runs the same version (the same release, or the same pinned SHA) on its
  default branch with green CI and this repository's CI is green on it.
  Name that repository and file in the pull request.
- **Fixing a red scheduled run.** When a scheduled or nightly run fails and
  the cause is in this repository (a script, a test, a pin, a timeout), fix
  it. File for the owner only when the fix needs something in the list below.
- **Narrowing a check so a fix can land.** A bug fix that cannot land without
  narrowing an existing check (a test, a policy pattern, a lint rule): changing
  the check's own condition (a pattern or match, never a threshold) so it
  stops refusing what the fix needs, without naming that input. The narrowed
  check must still refuse everything else it refused before, a test must show
  it still refuses the rest, and the hive's review must approve. A change that
  names one file, path, ID, string or test case to skip is an exception, not
  narrowing. Say in the pull request what was narrowed and why. Narrowing
  under this rule is not weakening. It does not cover these, which still go
  to the owner: `Image gate` and what it runs, which is never weakened; any
  check that guards secrets, signing keys, permissions or the agents' own
  safety rules; the kernel, ZFS, signing and image compatibility checks; and
  any hard rule, fail-safe or image security-model check named in this file
  or the security docs. Nor does it cover turning a check off, lowering a
  threshold, or adding an exception or allow-list entry: those are weakening
  or bypassing and still go to the owner.
- **Waiting for the next scheduled run.** When the fix for a failing
  scheduled or nightly run has merged and only the next scheduled run can
  show it works, leave the issue open for that run. Do not ask the owner to
  run the workflow by hand or to approve the wait. When the run passes,
  close the issue with a link to the green run, unless the workflow already
  closed it. If the run fails again, keep working the same issue.

The other repositories also have a rule for the version bump of a scheduled
release. It has nothing to apply to here: this repository has no versioned
releases.

Decided for this repository:

- The weekly KDE update may move to a new Plasma series and merge it by
  itself once `Image gate` passes (decided on #95, 2027-01-01).
- Renovate updates dependencies and GitHub Actions. Never use Dependabot
  (#97).

Always ask the owner first for:

- signing keys, and anything that reads, moves or rotates a secret;
- a new permission, token scope, secret or repository setting;
- turning a check off, loosening it (except "Narrowing a check so a fix can
  land" above), or adding an exception or allow-list entry to one;
- upstream syncs or updates that are a major release or marked breaking
  (`!`), except a major update another repository already runs (see
  "Routine updates") and a new Plasma series (see "Decided for this
  repository" above);
- publishing a release outside the schedule, and anything about licensing.
