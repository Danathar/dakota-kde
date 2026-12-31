# The 7.3 long-term kernel (supported through October 2028). Dakota's own kernel
# is 7.3 today, but moves on to newer ones, which OpenZFS may not support yet.
# elements/dakota.bst puts this in place of freedesktop-sdk's
# components/linux.bst, and so in place of Dakota's kernel.
#
# This is Dakota's elements/core/linux-fdsdk.bst with the version from
# include/kernel.yml, as Bluefin server's elements/kernel/linux-lts.bst pins it.
# The configuration is Dakota's desktop configuration, read from the Dakota
# commit below, the last one checked with 7.3. Leave that commit alone when
# elements/dakota.bst moves: newer ones configure newer kernels.
#
# Differences from Dakota's kernel:
# - It trusts no certificate for signed modules. Dakota's kernel contains
#   Dakota's certificate, which has no use here because nothing here is signed.
# - Dakota's two patches are left out. They are for RISC-V and PowerPC.
kind: make
description: Linux 7.3 long-term kernel with Dakota's desktop configuration

(@):
- include/kernel.yml

sources:
- kind: tar
  url: kernel_pub:linux/kernel/v7.x/linux-%{linux-version}.tar.xz
  ref: '%{linux-sha256}'
- kind: tar
  url: https://github.com/projectbluefin/dakota/archive/3c0207af82a4148856ac75389bb4e80fdc5393e2.tar.gz
  ref: 2e0a998caef4771c793451aa56add021591725a36f56f04278ba0dab0deda31b
  directory: dakota

build-depends:
- freedesktop-sdk.bst:public-stacks/buildsystem-make.bst
- freedesktop-sdk.bst:components/bison.bst
- freedesktop-sdk.bst:components/cpio.bst
- freedesktop-sdk.bst:components/flex.bst
- freedesktop-sdk.bst:components/bc.bst
- freedesktop-sdk.bst:components/gzip.bst
- freedesktop-sdk.bst:components/pahole.bst
- freedesktop-sdk.bst:components/python3.bst
- freedesktop-sdk.bst:components/rsync.bst
- freedesktop-sdk.bst:components/rust.bst
- freedesktop-sdk.bst:components/rust-bindgen.bst
- freedesktop-sdk.bst:components/rust-src.bst
- freedesktop-sdk.bst:components/util-linux.bst
- freedesktop-sdk.bst:components/zstd.bst

variables:
  # kbuild strips the modules (INSTALL_MOD_STRIP=1).
  strip-binaries: ''
  optimize-debug: false
  kernel_arch: '%{arch}'
  src-arch: '%{kernel_arch}'
  (?):
  - arch == "x86_64":
      src-arch: x86
  - arch == "aarch64":
      kernel_arch: arm64

environment:
  ARCH: '%{kernel_arch}'
  # Built into the kernel; fixed so that builds are reproducible.
  KBUILD_BUILD_TIMESTAMP: 'Thu Nov 10 15:00:00 UTC 2011'
  KBUILD_BUILD_USER: 'tomjon'
  # Dakota builds for x86-64-v3. The kernel's own -march overrides the
  # compiler's default, and KCFLAGS comes after it.
  (?):
  - arch == "x86_64":
      KCFLAGS: "-march=x86-64-v3 -mtune=skylake"

config:
  configure-commands:
  - |
    make defconfig

  - |
    . ./dakota/files/linux/config-utils.sh
    rm -f expected-configs
    . ./dakota/files/linux/fdsdk-config.sh "%{arch}"

    # The script above sets these only together with a certificate to trust.
    enable MODULE_SIG
    value_str MODULE_SIG_KEY ""
    remove MODULE_SIG_ALL
    remove MODULE_SIG_FORCE
    remove MODULE_SIG_SHA1
    remove MODULE_SIG_SHA224
    remove MODULE_SIG_SHA256
    remove MODULE_SIG_SHA384
    enable MODULE_SIG_SHA512
    value_str MODULE_SIG_HASH "sha512"
    enable SECURITY_LOCKDOWN_LSM
    enable SECURITY_LOCKDOWN_LSM_EARLY

    # Dakota's zswap.compressor=zstd argument needs the compressor built in.
    enable CRYPTO_ZSTD
    . ./dakota/files/linux/dakota-config.sh

  - |
    # The configuration also names options that 7.3 does not have. Expect only
    # those that exist.
    find . -name 'Kconfig*' -exec grep -h '^[[:space:]]*\(menu\)\{0,1\}config[[:space:]]' {} + \
      | awk '{print $2}' | sort -u > .kconfig-symbols
    cp expected-configs expected-configs.orig
    while IFS= read -r cfg; do
      sym=${cfg#CONFIG_}
      if ! grep -qx "$sym" .kconfig-symbols; then
        echo "note: pruning expectation for ${cfg} (absent from this tree)" 1>&2
        sed -i "/^\(CONFIG_\)\{0,1\}${sym}$/d" expected-configs
      fi
    done < expected-configs.orig
    rm -f expected-configs.orig

  - |
    make -j1 olddefconfig

  - |
    # Stop if a driver or option that the configuration asks for is not set.
    . ./dakota/files/linux/config-utils.sh
    missing_configs=0
    for config in $(cat expected-configs); do
      if ! has "${config}"; then
        echo "Missing ${config}" 1>&2
        missing_configs=1
      fi
    done
    [ "${missing_configs}" = 0 ]

    # has() accepts =m; the zswap argument requires =y.
    grep -q '^CONFIG_CRYPTO_ZSTD=y$' .config

  # The layout that the rest of Dakota expects: everything under
  # /usr/lib/modules/<version>, and what building a module needs (custom/
  # zfs-modules.bst) in /usr/src/linux-<version>.
  install-commands:
  - |
    release=$(make -s kernelrelease)
    install -Dm644 "$(make -s image_name)" "%{install-root}%{indep-libdir}/modules/${release}/vmlinuz"
    install -Dm644 vmlinux "%{install-root}%{indep-libdir}/modules/${release}/vmlinux"
    install -Dm644 System.map "%{install-root}%{indep-libdir}/modules/${release}/System.map"
    install -Dm644 .config "%{install-root}%{indep-libdir}/modules/${release}/config"
    ZSTD_CLEVEL=19 make -j1 INSTALL_MOD_PATH="%{install-root}%{prefix}" INSTALL_MOD_STRIP=1 modules_install

  - |
    release=$(make -s kernelrelease)
    targetdir="%{install-root}%{prefix}/src/linux-${release}"

    rm "%{install-root}%{indep-libdir}/modules/${release}"/build

    to_copy=(
      Makefile
      Module.symvers
      .config
      "arch/%{src-arch}/include"
      "arch/%{src-arch}/Makefile"
      scripts
      include
    )
    if [ "$(scripts/config -s OBJTOOL)" = y ]; then
      to_copy+=(tools/objtool/objtool)
    fi
    for file in "${to_copy[@]}"; do
      targetfile="${targetdir}/${file}"
      dir="$(dirname "${targetfile}")"
      [ -d "${dir}" ] || install -d "${dir}"
      cp -aT "${file}" "${targetfile}"
    done

    ln -sr "${targetdir}" "%{install-root}%{indep-libdir}/modules/${release}/build"

  - |
    %{install-extra}

  (?):
  - arch == "aarch64":
      install-commands:
        (>):
        - |
          release=$(make -s kernelrelease)
          make -j1 INSTALL_DTBS_PATH="%{install-root}%{indep-libdir}/modules/${release}/dtbs" dtbs_install

public:
  bst:
    split-rules:
      devel:
        (>):
        - '%{indep-libdir}/modules/*/System.map'
        # About 0.5 GB of debug information.
        - '%{indep-libdir}/modules/*/vmlinux'
    overlap-whitelist:
    - "%{project_licensedir}"
    - "%{project_licensedir}/**"
