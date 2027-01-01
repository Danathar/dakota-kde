# The Aurora setup

This image sets KDE up the way [Aurora](https://getaurora.dev/) does. The files
are in [`files/aurora-setup`](../files/aurora-setup), adapted from
[get-aurora-dev/common](https://github.com/get-aurora-dev/common) at commit
`4ede213a`. [`custom/aurora-setup.bst`](../elements/custom/aurora-setup.bst)
installs them and [`custom/kde-extras.bst`](../elements/custom/kde-extras.bst)
adds the programs. The default theme and the double-click setting are in
[`kdeglobals`](../files/kde-config/usr/share/kde-settings/kde-profile/default/xdg/kdeglobals),
which [`custom/kde-config.bst`](../elements/custom/kde-config.bst) installs.

Aurora's name, logo and links are not used. Dakota's own files for updates,
signing and permissions are not replaced.

## What a new user gets

- One panel at the bottom with the browser, Bazaar, Konsole and the file manager
  pinned. A panel added later gets the same programs.
- The dark theme "Dakota KDE". "Dakota KDE Light" is in System Settings. Both
  are KDE's Breeze with this panel.
- Start menu favourites: browser, System Settings, Dolphin, Kate, Konsole and
  Bazaar.
- A double click opens files. Selecting text and pressing the middle mouse
  button does not paste it.
- The search (KRunner) floats in the middle of the screen and finds programs in
  Bazaar.

People who already have an account get the theme and the settings that they did
not change. Their panel and favourites stay as they are.

## Programs

Programs from Flathub are installed after the first start, when the computer has
a network. Until then their icons do not work. The list is
[`dakota-kde.preinstall`](../files/aurora-setup/usr/share/flatpak/preinstall.d/dakota-kde.preinstall).
It replaces Bluefin's list of GNOME programs, so a computer that updates to this
image loses the programs that only Bluefin's list has. Their data stays.

| Part of Aurora | Here |
| --- | --- |
| Default Flathub programs (Firefox, Thunderbird, Okular, Gwenview, Haruna, KCalc, input methods and others) | yes, the same list |
| Extra KDE programs to choose from | yes, `ujust bbrew`, then `full-desktop` |
| Bazaar start page | yes, without Aurora's banner and link |
| Kate with its plugins | yes, from Tromso |
| Bazaar in the search | yes, from Tromso |
| KSystemLog | yes, built here |
| Plasma Firewall | yes, built here, for firewalld |
| Oxygen theme | yes, built here |
| Plasma browser integration | yes, built here, with limits for browsers from Flathub, see [below](#browser-integration-and-the-flatpak-sandbox) |
| Dolphin and the password prompt | yes, part of [`custom/desktop.bst`](../elements/custom/desktop.bst) |
| Plasma on-screen keyboard (plasma-keyboard) | no: Tromso does not build it, so the setting that starts it is left out too |
| Welcome tour (plasma-welcome) | no: Tromso does not build it, and Aurora's pages are about Aurora |
| Aurora's documentation and help shortcuts | no: they lead to Aurora's support |

Bazaar's list of blocked programs and its installation hints stay Bluefin's.

### Browser integration and the Flatpak sandbox

KDE's release also has a module that connects browsers from Flathub. It is not
in this image: it lets such a browser start a program outside its sandbox, with
arguments that the browser chooses.
[`custom/plasma-browser-integration.bst`](../elements/custom/plasma-browser-integration.bst)
deletes it.

The Firefox that this image installs has a second way. Bluefin lets it use
`xdg-native-messaging-proxy`, which can start the integration program outside
the sandbox. The proxy passes it an argument that the browser chooses, so the
browser is pointed at a script that starts the program without arguments.

This does not close the sandbox: Firefox can still start the program and send it
requests, and the program runs with your account's rights. Whether KDE's add-on
works in a browser from Flathub has not been tried.

## Commands and terminal

`ujust` lists the commands. This image's own are in
[`90-distro.just`](../files/aurora-setup/usr/share/ublue-os/just/90-distro.just),
which Bluefin's command file reads before its own.

| Command | Change |
| --- | --- |
| `dakota-cli` | Aurora's `aurora-cli`: the enhanced terminal. `bluefin-cli` still works |
| `bbrew`, `install-fonts`, `toggle-tailscale`, `configure-boot-to-windows` | added from Aurora |
| `rebase-helper` | only rolls back. Bluefin's version switches to its GNOME images |
| `changelogs`, `file-issue` | about this repository |
| `confirm`, `verify`, `report`, `device-info`, `bluefin-apps`, `toggle-session-switch` | hidden, because they are for Bluefin's issues, its report program and gaming images. They say what to use instead |

The terminal greeting names `dakota-cli` and links to this repository. The fish
shell is installed, and `open` opens a file or link from bash.

## What was left out

| Part of Aurora | Why |
| --- | --- |
| Wallpapers | their licence is given as "CC-BY-SA" without a version. KDE's own wallpaper is used |
| Logo in the start menu, boot splash, About page and terminal | it is Aurora's logo. KDE's icon and splash are used |
| zsh setup | Bluefin's zsh files and those of the zsh package have the same names |
| `toggle-devmode`, `dx-group` | there is no developer edition of this image |
| `toggle-iwd`, Fedora changelogs, `rpm-ostree` and `dnf` steps | made for Fedora |
| `toggle-dinosaurs` | downloads Bluefin's wallpapers with a service that is not here |
| `powerwash` | Aurora's factory reset. It runs `bootc install reset --experimental`, which has not been tried here |
| `setup-sunshine` | the program is not in the image |
| `install-opentabletdriver` | downloads files that nobody checks and installs them as administrator |
| `toggle-update-notifications` | not known to work with the update program here |
| Aurora's `ublue-rollback-helper` and its System Settings page | switch between Aurora's images |
| Signature policy, registry and `sudoers` files | Dakota's are used |

## How it is checked

[`tests/aurora-setup.test.sh`](../tests/aurora-setup.test.sh) reads the files:
the main settings, the pinned programs, that the lists of programs agree, that no
file names Aurora as its own, and which commands `ujust` lists.

[`scripts/boot-test.py`](../scripts/boot-test.py) logs a new user in to the built
image. The theme, the panel and the favourites must be the ones above, Kate,
KSystemLog, fish and the browser integration's program must be there, the module
for Flathub browsers must not, browsers must start the integration program
without arguments, and no file in `/etc` or `/usr/share` may link to
Aurora, except the licence notice. It does
not check that Oxygen and Plasma Firewall are there, does not open the programs,
does not wait for the ones from Flathub and does not run the `ujust` commands.
