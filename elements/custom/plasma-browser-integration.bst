# Connects browsers to Plasma: media controls, downloads and tabs. The browser
# also needs KDE's add-on.
#
# The same release as the rest of Plasma. `just update-plasma` moves them all.
#
# The release also installs a kded module for browsers from Flathub. Every
# Plasma session loads it, and it lets such a browser start a program outside
# its sandbox with arguments that the browser chooses, so it is deleted.
#
# That is not the only way out of the sandbox. Bluefin lets the Firefox from
# Flathub use xdg-native-messaging-proxy, which reads the manifests that this
# release installs and passes the host an argument that the browser chooses. So
# every manifest points at a script that starts the host without arguments.
kind: cmake

sources:
  - kind: tar
    url: https://download.kde.org/stable/plasma/6.8.4/plasma-browser-integration-6.8.4.tar.xz
    ref: 272908be54a192eafdfea2dc5684659b1c1a4881c6c1e24b8def5d2067f96aa5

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
      - |
        wrapper="%{libexecdir}/plasma-browser-integration-host-no-args"
        mkdir -p "%{install-root}%{libexecdir}"
        printf '#!/bin/sh\nexec %s\n' "%{bindir}/plasma-browser-integration-host" \
          > "%{install-root}$wrapper"
        chmod 755 "%{install-root}$wrapper"
        manifests="$(find "%{install-root}" -name org.kde.plasma.browser_integration.json)"
        test -n "$manifests"
        for manifest in $manifests; do
          sed -i "s|\"path\": \"[^\"]*\"|\"path\": \"$wrapper\"|" "$manifest"
          grep -qF "\"path\": \"$wrapper\"" "$manifest"
        done

variables:
  cmake-local: >-
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DBUILD_TESTING=OFF
    -DKF_SKIP_PO_PROCESSING=ON
