# The OpenZFS kernel modules (spl and zfs), built against custom/linux-lts.bst.
# custom/kernel-modules.bst puts them in the image next to that kernel's own
# modules. The commands are custom/zfs.bst, built from the same source.
#
# Adapted from Bluefin server's elements/zfs/openzfs.bst.
kind: manual

(@):
- include/kernel.yml

sources:
- kind: tar
  url: github_files:openzfs/zfs/releases/download/zfs-%{zfs-version}/zfs-%{zfs-version}.tar.gz
  ref: '%{zfs-sha256}'

build-depends:
- freedesktop-sdk.bst:public-stacks/buildsystem-autotools.bst
- filename: custom/linux-lts.bst
  strict: true
# The kernel's objtool links libelf and libxxhash.
- freedesktop-sdk.bst:components/elfutils.bst
- freedesktop-sdk.bst:components/xxhash.bst
- freedesktop-sdk.bst:components/kmod.bst
- freedesktop-sdk.bst:components/zstd.bst

variables:
  # kbuild strips the modules (INSTALL_MOD_STRIP=1).
  strip-binaries: ''

config:
  configure-commands:
  - |
    kver=$(ls "%{indep-libdir}/modules")
    ./configure \
      --prefix="%{prefix}" \
      --with-config=kernel \
      --with-linux="%{prefix}/src/linux-${kver}" \
      --with-linux-obj="%{prefix}/src/linux-${kver}"

  build-commands:
  - make -j%{max-jobs}

  install-commands:
  - |
    make -j1 -C module modules_install \
      DESTDIR="%{install-root}" \
      INSTALL_MOD_PATH="%{install-root}%{prefix}" \
      INSTALL_MOD_STRIP=1
