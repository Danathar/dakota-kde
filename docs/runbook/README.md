# Runbook

What to watch and what to do when it fails. Nothing here sends alerts of its
own: check the **Actions** tab. GitHub's own notifications depend on your
account settings.

## Scheduled runs

| Workflow | When (UTC) |
| --- | --- |
| Build the image | daily 10:00, and on pushes to `main` that can change the image or its boot check |
| Update an installed system | daily 14:00 |
| nightly-compliance | daily 04:30 |
| Update Dakota | Mondays 06:00 |
| Update the kernel and ZFS | Wednesdays 06:00 |
| agent-audit | Mondays 07:00 |
| Update KDE | Thursdays 06:00 |
| Update Plasma | Fridays 06:00 |

## When something fails

1. Open the failed run and read the first failing step.
2. For **Build the image**, download the `build-logs` artifact if the run has
   one.
3. Look up the symptom in
   [troubleshooting](../reference.md#troubleshooting).
4. Re-run the failed jobs if the cause was outside the repository (a download
   or registry error). Otherwise open an issue with a link to the run.

**Build the image** retries by itself: **Resume a build** re-runs its failed
jobs up to twice, so a run has up to three attempts. Act once the third attempt
has failed. Runs for pull requests from forks are not retried.

## Specific cases

- **Bad image published.** On an affected computer, run
  `sudo bootc rollback` and then `sudo systemctl reboot`. After the reboot,
  run `sudo systemctl disable --now uupd.timer`, or the automatic update can
  install the bad image again. Revert the commit on `main` through a pull
  request so that the next build replaces the image. Once that image is
  published, run `sudo systemctl enable --now uupd.timer` on the computer.
  If a Dakota update caused it, also disable **Update Dakota** in the Actions
  tab until Dakota has a fix. Its pull requests merge themselves once
  `Image gate` passes. The same goes for a KDE update and **Update KDE**. For a
  bad Plasma release, disable **Update Plasma** until KDE has a fixed one.
- **Update an installed system fails.** Computers that follow the image may
  not get updates, or may not start after one. Read the `boot-test:` lines in
  the log: they name the check that failed. If the log says that `:latest`
  moved during the test, run it again. If only the `cannot update` job failed,
  read its `ERROR:` line. `the test passed a system that cannot update` means
  that the test itself no longer notices one. Anything else there, such as a
  registry, network or boot problem, is not that: run the job again.
- **End-to-end fails before installing.** It installs the image that `main`
  published. Check that **Build the image** has succeeded.
- **An update pull request stays open.** Its `Image gate` failed or is still
  running. Open that check. After a failure, the next weekly run of **Update
  Dakota**, **Update KDE** or **Update Plasma** tries again on the same pull
  request, with the newest commit or release and what `main` has by then.
- **A pull request waits on a required check.** Compare the required check
  names in the rules for `main` (**Settings → Rules**) with the names in the
  pull request's **Checks** tab. For a missing name, search
  `.github/workflows/` for the job that reports it. If `main` has that job and
  the branch does not, update the branch from `main`.
