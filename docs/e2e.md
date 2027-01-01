# End-to-end screenshots

`scripts/e2e-install.py` boots the live ISO in QEMU with an empty virtual
disk. The live session must open the installer window
(`step-01-live-welcome.png`) and its form for the first account
(`step-02-account-setup.png`). It then installs with an account, without
encryption (`step-03-install-finished.png`), and boots the installed disk on
its own. That disk must:

- show the SDDM login screen (`step-04-disk-boot.png`),
- hold nothing of the live session,
- have the account as an administrator, and accept its password and no other,
  asked through PAM as SDDM asks, and
- start a Plasma session for the account and keep it running
  (`step-05-logged-in.png`).

The test talks to the install service directly. It does not type into the
installer window or the login screen. Serial logs (`install-serial.log`,
`disk-serial.log`) are saved alongside the PNGs.

```sh
just iso-local                      # or `just iso` for the published image
just e2e-install .build-iso/my-image-live.iso e2e-out
```

`scripts/e2e-screenshots.sh` (`just e2e-screenshots`) is a simpler timed
capture for any disk image or ISO:

```sh
just e2e-screenshots .build-iso/out.iso e2e-out
```

`e2e-install.py` uses KVM automatically when `/dev/kvm` is writable, and locates
OVMF automatically. `e2e-screenshots.sh` does neither: to use KVM, set
`QEMU_ARGS="-enable-kvm -cpu host"`. Set `QEMU_MEMORY` (or `BOOT_WAIT` and
`QEMU_ARGS` for `e2e-screenshots.sh`) to suit the image. Run
`tests/e2e-install.test.sh` and `tests/e2e-screenshots.test.sh` to test the
scripts themselves (both use a fake QEMU).

## In GitHub Actions

`scripts/e2e-comment.sh OUTDIR BASE_URL` writes the comment body: one image
per screenshot, under a hidden `<!-- e2e-screenshots -->` marker so the job
can find and update its comment. `BASE_URL` is wherever the job published the
PNGs (a PNG in an artifact has no public URL; use a branch, a release or a
Pages site). `tests/e2e-comment.test.sh` tests it.

[`build-iso.yml`](../.github/workflows/build-iso.yml) runs `e2e-install.py` on
the ISO it makes after each build on `main`, and uploads the result as the
`iso-install-test` artifact.

`.github/workflows/e2e.yml` runs on pull requests and by hand. On most pull
requests, its `e2e` job only tests the scripts. When a pull request changes
`iso/`, `iso.justfile` or `scripts/e2e-install.py`, the job also builds an ISO
with the pull request's installer and the image that `main` published, not one
built from the pull request, and installs from it. When the pull request
can change the image, [`build.yml`](../.github/workflows/build.yml) builds it,
installs it and boots it with `scripts/boot-test.py`, and uploads screenshots
and logs as the `boot-test` artifact.

Run by hand, `e2e` always builds a live ISO of
`ghcr.io/<owner>/<image>:latest` with `just iso`, installs from it onto a
virtual disk and boots the installed disk with `scripts/e2e-install.py`,
uploads `e2e-out/` as the `e2e-out` artifact, and lists the files in the job
summary. It has a read-only token and no secrets. It fails until `build.yml`
has published an image. In a copy of the template that is not set up yet, it
only runs the script tests.

The second job, `post`, is for commenting the captured steps on a same-repo
pull request. When the `e2e` job captured none, it posts nothing.
The workflow does not use `scripts/e2e-comment.sh` yet.
