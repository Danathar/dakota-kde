/* global applet */
// Pinned programs of a newly made task manager, as with Add Panel > Default
// Panel. Plasma's own default pins Discover, which this image does not have.
// It is in Breeze because every global theme falls back to Breeze. Existing
// panels keep their pinned programs. Keep the list the same as in the layouts
// of the two Dakota KDE themes.
applet.currentConfigGroup = ["General"]
applet.writeConfig("launchers", [
    "preferred://browser",
    "applications:io.github.kolunmi.Bazaar.desktop",
    "applications:org.kde.konsole.desktop",
    "preferred://filemanager"
])
applet.reloadConfig()
