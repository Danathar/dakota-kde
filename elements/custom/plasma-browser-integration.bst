# Connects browsers to Plasma: media controls, downloads and tabs. The browser
# also needs KDE's add-on.
#
# The image's Plasma is a development snapshot that reports 6.6.80, so this is
# the last 6.6 release. Check the version again when elements/kde.bst moves.
#
# The release also installs a kded module for browsers from Flathub. Every
# Plasma session loads it, and it lets such a browser start a program outside
# its sandbox with arguments that the browser chooses, so it is deleted.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.6.7/plasma-browser-integration-6.6.7.tar.xz
    ref: 42916f4f3cf8c1bcd6eae099517a542c06b1ca1f16c6ba72e4589525af4bc1a5

# Qt is in /usr/lib, which the build sandbox does not search: without this
# qtpaths cannot start and cmake fails.
environment:
  LD_LIBRARY_PATH: /usr/lib

build-depends:
  - freedesktop-sdk.bst:public-stacks/buildsystem-cmake.bst
  - freedesktop-sdk.bst:components/mesa-headers.bst

# Qt, the KDE Frameworks and Plasma.
depends:
  - kde.bst:kde/org.kde.plasma.desktop.bst

config:
  install-commands:
    (>):
      - |
        module="$(find "%{install-root}" -name browserintegrationflatpakintegrator.so)"
        test -n "$module"
        rm "$module"

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
