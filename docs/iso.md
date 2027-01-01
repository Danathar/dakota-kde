# Installer ISO

A live ISO of your image: boot it from a USB stick to try your image and
install it. Installed computers update from `ghcr.io/danathar/dakota-kde:latest`.

No workflow publishes an ISO. Build it on your own computer, or take the test
ISO from an Actions run of your own repository.

It's [Dakota's live ISO](https://github.com/projectbluefin/dakota/blob/main/docs/live-iso.md)
with a KDE Plasma live session (the files in `iso/`), so nothing extra gets
compiled. x86_64 with UEFI only. If the caches don't
have Dakota's ISO tools, `just iso` stops with an error instead of building
them.

## Build it on your own computer

You need podman, [just](https://github.com/casey/just), skopeo and about
30 GB free. Testing needs QEMU, UEFI firmware (`edk2-ovmf` or `ovmf`) and
KVM.

```sh
just iso          # ISO of ghcr.io/danathar/dakota-kde:latest, into .build-iso/
just iso-test     # boot it in QEMU; prints PASS or FAIL
just boot-iso     # try the installer in a QEMU window (empty 64 GB disk)
just clean-iso    # start over
```

`just build` then `just iso-local` makes an ISO of an image you built
yourself. `just iso IMAGE ORIGIN` makes one of any image, for example:

```sh
just iso docker://ghcr.io/danathar/dakota-kde:testing ghcr.io/danathar/dakota-kde:testing
```

`IMAGE` is what goes on the ISO; `ORIGIN` is where installed computers get
updates.

## Or take it from your own Actions run

After each successful build on `main`, CI makes an ISO, boots it, installs
from it to an empty virtual disk and logs in on that disk
([what the test checks](e2e.md)). Only an ISO that passes is kept.
Open **Actions → Build the live ISO**, pick the newest green run and download
`dakota-kde-live-iso` under **Artifacts**. It holds the ISO and its SHA-256
checksum file. You must be signed in to GitHub. The artifact goes away after 14
days; run the workflow by hand for a new one. The `iso-boot-log` artifact, kept
for 7 days, has the serial log of the ISO's boot, also when a run fails after
starting the ISO.

The ISO is about 5 GB. In a private repository on the Free plan it does not
fit in the Actions storage, so build it on your own computer.

## Write it to a USB stick

This erases the stick. Write to the whole device, not a partition:

```sh
lsblk                                   # find the stick, for example /dev/sdX
sudo dd if=dakota-kde-live.iso of=/dev/sdX bs=4M status=progress oflag=direct
sync
```

Fedora Media Writer, GNOME Disks (**Restore Disk Image**) and Ventoy work
too. Boot the stick in UEFI mode.

## Install

The stick starts a KDE Plasma live session without a password, and the
installer opens in it. If you close it, **Install Bluefin** in the application
menu opens it again.

- **Install** wipes the disk you pick: one EFI partition and one btrfs
  root. No dual boot.
- With a TPM 2.0, encryption is on by default. The disk unlocks by itself
  with the TPM, or you choose a passphrase that you type at every start.
- Without a TPM, encryption is off by default. You can turn it on with a
  passphrase.
- An encrypted install gives you a recovery key at the end. Save it.
- After you confirm the disk, a form asks for your name, a username and a
  password. That account is the administrator of the new system. Nothing is
  erased before you fill it in.
- Stay in the live session until the installer says it is done, then restart
  and log in with your account at the SDDM login screen. The live user and its
  files are removed at that start.
- Flatpaks download at the end, or on first boot if you're offline.
- The installer does not ask for a language, time zone or keyboard layout. Set
  them in System Settings after you log in. The password form uses the live
  session's keyboard layout.

After the install, `sudo bootc status` shows the image the computer
follows, and `sudo bootc upgrade` updates it right away.

CI tests the install without encryption and in a virtual machine only. Some
text in the live session and installer says "Bluefin". That comes from Dakota.

## Escape Hatch: a USB stick or a Windows PC

[Escape Hatch](https://github.com/tuna-os/escape-hatch#your-own-image) can
also use your image. It first checks that your repository signed the image,
and refuses an image that is unsigned or signed by another repository.

The image must:

- be public on `ghcr.io` or `quay.io`,
- have a `linux/amd64` version, and
- carry a keyless cosign signature, made by a workflow on the `main` branch
  of its source repository.

`build.yml` pushes to `ghcr.io` and [signs](signing.md) every build on `main`
this way, so you need no signing setup.

The signature shows only who built the image. It does not show that the image
is safe or that it starts. The image does not come from TunaOS.

- **USB stick, with the Linux app:** choose **Use Your Own Image…** in the
  menu of the first USB step. Enter `ghcr.io/danathar/dakota-kde:latest` and the
  repository that signed it, `danathar/dakota-kde`. No test has yet built and
  written a real custom image with the app.
- **USB stick, on the command line:** the Escape Hatch helper builds an ISO
  of your image. Then [write it to a USB stick](#write-it-to-a-usb-stick):

  ```sh
  tunaos-media-helper build --image ghcr.io/danathar/dakota-kde:latest \
    --signed-by danathar/dakota-kde --out dakota-kde.iso
  ```

  See the helper's
  [README](https://github.com/tuna-os/escape-hatch/blob/main/helper/README.md)
  and [protocol](https://github.com/tuna-os/escape-hatch/blob/main/helper/PROTOCOL.md)
  for the other options.
- **Windows PC:** the Escape Hatch engine is for moving the PC to your image.
  The app window has no field for your own image yet, so use the command
  line. Run it as an administrator:

  ```powershell
  wootc-engine.exe install --image ghcr.io/danathar/dakota-kde:latest `
    --signed-by danathar/dakota-kde --username NAME --password ...
  ```

  Use the beta or stable channel: the alpha channel and branded installers
  refuse your own image. A full Windows move of a custom image has no
  end-to-end (E2E) test run yet. See
  [Custom images on Windows](https://github.com/tuna-os/escape-hatch/blob/main/windows/docs/custom-images.md)
  for the limits.

`--signed-by` names the GitHub repository that must have signed the image. For
`ghcr.io/danathar/dakota-kde:TAG` you can leave it out: the signer is then the
repository with the image's own name, `danathar/dakota-kde`. An image on `quay.io`
always needs it.

The website, iso.tunaos.org, does not build images from arbitrary owners. Use
one of the ways above.
