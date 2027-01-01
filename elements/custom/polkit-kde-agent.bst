# The window that asks for the administrator password in a Plasma session
# (polkit-kde-agent-1). Tromso has no element for it at the commit that
# elements/kde.bst pins. plasma-workspace.target already starts its user
# service, plasma-polkit-agent.service.
#
# The image's Plasma is a development snapshot that reports 6.6.80, so this is
# the last 6.6 release. Check the version again when elements/kde.bst moves.
kind: cmake

# Qt's build tools are in /usr/lib and have no rpath. Tromso's project.conf
# sets this for its own elements, but it does not apply to ours.
environment:
  LD_LIBRARY_PATH: /usr/lib

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.6.7/polkit-kde-agent-1-6.6.7.tar.xz
    ref: 741eb8cff6f09f2193d08869af9643c3c84e0ddb5436f3f929fc6adf44862586

build-depends:
  - freedesktop-sdk.bst:public-stacks/buildsystem-cmake.bst
  - freedesktop-sdk.bst:components/mesa-headers.bst
  - freedesktop-sdk.bst:components/polkit.bst

# Qt, the KDE Frameworks and polkit-qt-1.
depends:
  - kde.bst:kde/org.kde.plasma.desktop.bst

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
