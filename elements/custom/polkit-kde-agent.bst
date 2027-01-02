# The window that asks for the administrator password in a Plasma session
# (polkit-kde-agent-1). Tromso has no element for it at the commit that
# elements/kde.bst pins. plasma-workspace.target already starts its user
# service, plasma-polkit-agent.service.
#
# The same release as the rest of Plasma. `just update-plasma` moves them all.
kind: cmake

# Qt's build tools are in /usr/lib and have no rpath. Tromso's project.conf
# sets this for its own elements, but it does not apply to ours.
environment:
  LD_LIBRARY_PATH: /usr/lib

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.8.4/polkit-kde-agent-1-6.8.4.tar.xz
    ref: c0a36d7864ce08d8e34f11c910c933afb1f0374e7add85dc6bf1852c1d9277a1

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
