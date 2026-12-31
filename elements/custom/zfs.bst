# OpenZFS without its kernel modules: zpool, zfs, the event daemon, the udev
# rules and the systemd units that import and mount pools at startup. The
# modules are custom/zfs-modules.bst.
#
# Adapted from Bluefin server's elements/zfs/openzfs.bst. Server loads ZFS as an
# add-on; here it is part of the image, so /etc stays where upstream puts it
# and the module is loaded through modules-load.d.
kind: autotools

(@):
- include/kernel.yml

sources:
- kind: tar
  url: github_files:openzfs/zfs/releases/download/zfs-%{zfs-version}/zfs-%{zfs-version}.tar.gz
  ref: '%{zfs-sha256}'
- kind: local
  path: files/zfs
  directory: dakota-kde

build-depends:
- freedesktop-sdk.bst:public-stacks/buildsystem-autotools.bst

depends:
- freedesktop-sdk.bst:public-stacks/runtime-gnu.bst
- freedesktop-sdk.bst:components/kmod.bst
- freedesktop-sdk.bst:components/libtirpc.bst
- freedesktop-sdk.bst:components/openssl.bst
- freedesktop-sdk.bst:components/systemd-libs.bst
- freedesktop-sdk.bst:components/util-linux-libs.bst
- freedesktop-sdk.bst:components/zlib.bst
# Opened at run time for encryption keys at an https:// address.
- freedesktop-sdk.bst:components/curl.bst

variables:
  conf-local: >-
    --enable-shared
    --disable-static
    --runstatedir=/run
    --with-config=user
    --with-mounthelperdir=%{bindir}
    --with-udevdir=%{indep-libdir}/udev
    --with-udevruledir=%{indep-libdir}/udev/rules.d
    --enable-systemd
    --with-systemdunitdir=%{indep-libdir}/systemd/system
    --with-systemdpresetdir=%{indep-libdir}/systemd/system-preset
    --with-systemdgeneratordir=%{indep-libdir}/systemd/system-generators
    --with-systemdmodulesloaddir=%{indep-libdir}/modules-load.d
    --with-dracutdir=%{indep-libdir}/dracut
    --disable-sysvinit
    --disable-pyzfs
    --with-python=no
    --disable-pam
    --with-tirpc
    --without-libunwind
  make-install-args: >-
    %{make-args}
    DESTDIR="%{install-root}"
    bashcompletiondir="%{datadir}/bash-completion/completions"
    install
  remove-libtool-libraries: "true"

config:
  install-commands:
    (>):
    # Not used here: hooks for starting the system itself from ZFS, and
    # upstream's test suite.
    - |
      rm -rf \
        "%{install-root}%{indep-libdir}/dracut" \
        "%{install-root}%{datadir}/initramfs-tools" \
        "%{install-root}%{datadir}/zfs/zfs-tests" \
        "%{install-root}%{datadir}/zfs/test-runner" \
        "%{install-root}%{datadir}/zfs/runfiles"
      rm -f \
        "%{install-root}%{datadir}/zfs"/*.sh \
        "%{install-root}%{bindir}/raidz_test" \
        "%{install-root}%{bindir}/ztest"

    # The import and mount units run only when the module is loaded. Upstream
    # leaves that to udev, which can be too late.
    - |
      echo zfs > "%{install-root}%{indep-libdir}/modules-load.d/zfs.conf"

    - |
      install -Dm755 dakota-kde/zfs-mount-readonly-root \
        "%{install-root}%{libexecdir}/zfs-mount-readonly-root"
      install -Dm644 dakota-kde/zfs-mount-readonly-root.conf \
        "%{install-root}%{indep-libdir}/systemd/system/zfs-mount.service.d/10-readonly-root.conf"

public:
  bst:
    split-rules:
      devel:
        (>):
        - '%{libdir}/lib*.so'
