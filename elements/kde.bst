# KDE Plasma, from tuna-os's KDE image (github.com/tuna-os/tromso), as a
# junction. Its freedesktop-sdk, gnome-build-meta and plugin junctions are
# replaced with this project's (Dakota's), so NetworkManager, accountsservice
# and shared libraries have a single copy and come from the cache.
#
# Keep this on a commit whose own image build succeeded. `just update-kde` (and
# the weekly update-kde.yml workflow) moves it to the newest such commit.
#
# Tromso's own Plasma is a development snapshot, so the patch below swaps it for
# a KDE release. `just update-plasma` (and the weekly update-plasma.yml) moves
# that release. If Tromso changes its Plasma elements, the patch stops applying
# and the build fails: redo it, or drop it once Tromso has a released Plasma.
# The second patch applies only after the first: dropping the first means redoing
# the second (docs/reference.md, "Where Plasma comes from").
kind: junction

sources:
- kind: tar
  url: https://github.com/tuna-os/tromso/archive/b0496043f9bd4431367f4ea8a52973c21c08d395.tar.gz
  ref: 560901a513d1f7801e351ae8284d053182abfd8248e57a6d3a41a75b283e4592
- kind: patch
  path: patches/tromso/plasma-release.patch
# Tromso builds some libraries without declaring what they link against.
- kind: patch
  path: patches/tromso/runtime-depends.patch

config:
  options:
    arch: '%{arch}'
  overrides:
    freedesktop-sdk.bst: freedesktop-sdk.bst
    gnome-build-meta.bst: gnome-build-meta.bst
    plugins/buildstream-plugins.bst: dakota.bst:plugins/buildstream-plugins.bst
    plugins/buildstream-plugins-community.bst: dakota.bst:plugins/buildstream-plugins-community.bst
