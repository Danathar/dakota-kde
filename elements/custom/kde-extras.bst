# The KDE programs and the shell that Aurora adds to Plasma. Tromso has the
# first three at the commit that elements/kde.bst pins. The others are built
# from KDE's releases.
kind: stack

depends:
  # The Kate editor with its plugins.
  - kde.bst:kde/apps/kate.bst
  # Finds programs in Bazaar from the search (KRunner).
  - kde.bst:tromso/krunner-bazaar.bst
  - kde.bst:kde-linux-deps/fish.bst
  - custom/ksystemlog.bst
  - custom/oxygen.bst
  - custom/plasma-browser-integration.bst
  - custom/plasma-firewall.bst
