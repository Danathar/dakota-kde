# KDE set up the way Aurora does it: panel, look, settings, default programs,
# app store page, ujust commands and terminal greeting. docs/aurora.md lists
# what is here, what is not and why. The licence and the notice of Aurora's
# files are in files/aurora-setup/usr/share/licenses/aurora-common/.
#
# Some files replace Bluefin's. This element depends on bluefin/common.bst, so
# it stages after it in the image and its files win. None of them is an update,
# signing or policy file.
kind: manual

sources:
  - kind: local
    path: files/aurora-setup

build-depends:
  - dakota.bst:core/sandbox-tools.bst

depends:
  - dakota.bst:bluefin/common.bst

variables:
  strip-binaries: ""

config:
  install-commands:
    - |
      mkdir -p "%{install-root}%{prefix}" "%{install-root}%{sysconfdir}"
      cp -r usr/. "%{install-root}%{prefix}/"
      cp -r etc/. "%{install-root}%{sysconfdir}/"

public:
  bst:
    overlap-whitelist:
      - /etc/bazaar/curated.yaml
      - /etc/uwelcome/config.toml
      - /usr/share/ublue-os/bling/env.sh
      - /usr/share/ublue-os/homebrew/full-desktop.Brewfile
      - /usr/share/ublue-os/homebrew/system-flatpaks.Brewfile
    integration-commands:
      # Bluefin's lists install GNOME programs on every system. This image's
      # own list replaces all of them, also ones that Bluefin adds later.
      - |
        for list in %{datadir}/flatpak/preinstall.d/*.preinstall; do
          case "$list" in
            */dakota-kde.preinstall) ;;
            *) rm -f "$list" ;;
          esac
        done
