# The Oxygen theme. The image has no Qt 5, and the build sandbox no gzip for
# compressed theme files.
#
# The same release as the rest of Plasma. `just update-plasma` moves them all.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.8.4/oxygen-6.8.4.tar.xz
    ref: 8648f1770dba40b48e03a3a5c6a3b18c14a981a62b67fd848bce5ea7342b463d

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
