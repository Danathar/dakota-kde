# The system log viewer. It must find systemd's library: without it the program
# builds, but cannot read the journal, the only system log here.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/release-service/26.12.0/src/ksystemlog-26.12.0.tar.xz
    ref: 450d369af3522101df6c6197a3b5f562ec6b765c87a34180e9f1db9f0d5bcd2a

# Qt is in /usr/lib, which the build sandbox does not search: without this
# qtpaths cannot start and cmake fails.
environment:
  LD_LIBRARY_PATH: /usr/lib

build-depends:
  - freedesktop-sdk.bst:public-stacks/buildsystem-cmake.bst
  - freedesktop-sdk.bst:components/mesa-headers.bst
  - freedesktop-sdk.bst:components/systemd-libs.bst

# Qt, the KDE Frameworks and Plasma.
depends:
  - kde.bst:kde/org.kde.plasma.desktop.bst

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
    -DCMAKE_REQUIRE_FIND_PACKAGE_Journald=ON
    -DCMAKE_DISABLE_FIND_PACKAGE_KF6DocTools=ON
