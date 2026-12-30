# Quality signals

Where to look today. There is no combined dashboard or generated report.

| Signal | Where |
| --- | --- |
| Image build (push to `main`, daily) | **Actions → Build the image** |
| ISO build and boot test | **Actions → Build the live ISO** |
| Pull request checks | the pull request's **Checks** tab: lint, build estimate, shellcheck, examples, zizmor |
| Install and boot screenshots, serial logs | the `e2e-out` artifact of an **End-to-end screenshots** run, kept 14 days |
| Build logs | the `build-logs` artifact of a **Build the image** run, kept 7 days |
| DDI build and boot | **Actions → Build and boot the DDI example** (run by hand) |
| Open bugs | the repository's **Issues** tab |

Test coverage is not measured.
