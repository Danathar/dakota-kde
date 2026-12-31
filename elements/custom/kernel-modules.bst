# The kernel and every kernel module in the image: Dakota's
# bluefin/unsigned-modules.bst, which here holds custom/linux-lts.bst, plus the
# OpenZFS modules. elements/dakota.bst puts this in place of the element that
# Dakota's boot layer and initramfs take their modules from, so the boot layer
# indexes the ZFS modules with the rest and modprobe finds them.
kind: manual

build-depends:
- dakota.bst:core/sandbox-tools.bst
- filename: dakota.bst:bluefin/unsigned-modules.bst
  strict: true
- filename: custom/zfs-modules.bst
  strict: true

variables:
  strip-binaries: ''

config:
  install-commands:
  - |
    # Two directories here mean that ZFS was built for another kernel.
    versions=(%{indep-libdir}/modules/*)
    if [ "${#versions[@]}" -ne 1 ]; then
      echo "ERROR: expected one kernel, found: ${versions[*]}" >&2
      exit 1
    fi
    for module in spl zfs; do
      ls "${versions[0]}/extra/${module}.ko"*
    done
    mkdir -p "%{install-root}%{indep-libdir}"
    cp -rT "%{indep-libdir}/modules" "%{install-root}%{indep-libdir}/modules"
