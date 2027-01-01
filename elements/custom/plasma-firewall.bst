# The firewall page in System Settings. The base has firewalld and no ufw.
#
# The image's Plasma is a development snapshot that reports 6.6.80, so this is
# the last 6.6 release. Check the version again when elements/kde.bst moves.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.6.7/plasma-firewall-6.6.7.tar.xz
    ref: ad934b70c57941d94ff4fc6d47419d600acf6870576a4c51cab53ae86f59fded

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

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
    -DBUILD_UFW_BACKEND=OFF
