# Quality signals

Where to look today. There is no combined dashboard or generated report.

| Signal | Where |
| --- | --- |
| Image build (push to `main`, daily, pull requests that can change the image) | **Actions → Build the image** |
| Update of an installed system: the newest older published image with different content is installed, updated to `:latest`, restarted and checked (daily, and pull requests that change the test) | **Actions → Update an installed system**. Its `cannot update` job installs a system that cannot get updates and passes only if the test notices |
| ISO build and boot test | **Actions → Build the live ISO** |
| Pull request checks | the pull request's **Checks** tab: `Image gate` (required: image build and boot test), lint, build estimate, shellcheck, examples, zizmor, script tests (**End-to-end screenshots**) |
| Action pins, matching `BST2_IMAGE` and bst-ci pins, zizmor (daily) | **Actions → nightly-compliance** |
| Install and boot screenshots, serial logs | the artifacts of a run that installed and booted an image, such as `boot-test` from **Build the image**, `update-test-*` from **Update an installed system** or `e2e-out` from **End-to-end screenshots**, kept 14 days |
| Build logs | the `build-logs` artifact of a **Build the image** run, kept 7 days |
| DDI build and boot | none for now: **Build and boot the DDI example** is switched off in the Actions settings (as of 2026-12-30) |
| Open bugs | the repository's **Issues** tab |

Test coverage is not measured.
