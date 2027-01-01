# The Oxygen theme. The image has no Qt 5, and the build sandbox no gzip for
# compressed theme files.
#
# The image's Plasma is a development snapshot that reports 6.6.80, so this is
# the last 6.6 release. Check the version again when elements/kde.bst moves.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.6.7/oxygen-6.6.7.tar.xz
    ref: 1f3ba357400b41f8477ac7ec56c68d92648c53a05c53977a41972a9f953363e5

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

# The release links KF6::IconThemes, which none of its code uses, and never
# looks for it, so cmake stops. Drop the link.
config:
  configure-commands:
    (<):
      - sed -i '/KF6::IconThemes/d' kdecoration/config/CMakeLists.txt

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
    -DBUILD_QT5=OFF
    -DGZIP_DESKTOPTHEME_SVG=OFF
