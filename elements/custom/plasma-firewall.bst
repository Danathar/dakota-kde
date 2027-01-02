# The firewall page in System Settings. The base has firewalld and no ufw.
#
# The same release as the rest of Plasma. `just update-plasma` moves them all.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.8.4/plasma-firewall-6.8.4.tar.xz
    ref: cccb7a3746935f84c5c4c711677af8431c363805ae81d5f31abd11e9cb4d16b2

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
