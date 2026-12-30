# Runbook

What to watch and what to do when it fails. Nothing here sends alerts of its
own: check the **Actions** tab. GitHub's own notifications depend on your
account settings.

## Scheduled runs

| Workflow | When (UTC) |
| --- | --- |
| Build the image | daily 10:00, and on pushes to `main` that change more than `.md` files |
| Update Dakota | Mondays 06:00 |
| Update bst-ci | Tuesdays 06:00 |

## When something fails

1. Open the failed run and read the first failing step.
2. For **Build the image**, download the `build-logs` artifact if the run has
   one.
3. Look up the symptom in
   [troubleshooting](../reference.md#troubleshooting).
4. Re-run the failed jobs if the cause was outside the repository (a download
   or registry error). Otherwise open an issue with a link to the run.

## Specific cases

- **Bad image published.** On an affected computer, run
  `sudo bootc rollback`. Then revert the commit on `main` through a pull
  request so that the next build replaces the image.
- **End-to-end fails before installing.** It needs the image that `main`
  published. Check that **Build the image** has succeeded.
- **Update bst-ci only warns.** It needs the `BOT_TOKEN` secret
  ([updates](../reference.md#updates)).
- **A pull request waits on "Image gate".** The rules for `main` require a
  check with that name, and no workflow in this repository reports it. A
  maintainer has to add such a check or change the rule.
