#!/usr/bin/env bash
# KDE set up the way Aurora does it: the settings a new user gets, the default
# programs, the ujust commands, and no Aurora name or link of its own.
# scripts/boot-test.py checks the same setup in the running image.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
files="$root/files/aurora-setup"
share="$files/usr/share"
xdg=usr/share/kde-settings/kde-profile/default/xdg
theme=io.github.danathar.dakotakde.desktop

fail() { echo "FAIL: $*" >&2; exit 1; }
has_line() { grep -qxF -- "$2" "$1" || fail "$1 lacks the line: $2"; }
has_text() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }

# The image contains the setup and the programs.
for element in aurora-setup kde-extras; do
    has_line "$root/elements/custom/deps.bst" "  - custom/$element.bst"
done
for element in kde.bst:kde/apps/kate.bst kde.bst:tromso/krunner-bazaar.bst \
    kde.bst:kde-linux-deps/fish.bst custom/ksystemlog.bst custom/oxygen.bst \
    custom/plasma-browser-integration.bst custom/plasma-firewall.bst; do
    has_line "$root/elements/custom/kde-extras.bst" "  - $element"
done

# The system calls itself Dakota KDE, in os-release and in the image's label.
# scripts/setup.sh gives a fork its own names, so only this repository is checked.
if grep -qxF "  image-repo: dakota-kde" "$root/elements/oci/image-base.bst"; then
    has_line "$root/elements/custom/os-release.bst" '  IMAGE_PRETTY_NAME: "Dakota KDE"'
    has_line "$root/elements/oci/image-base.bst" "  image-title: Dakota KDE"
fi

# Qt's module descriptions must not stay in the kernel's module directory.
has_text "$root/elements/custom/kde-config.bst" "rm -f %{indep-libdir}/modules/*.json"
# kmscon must not hold the display that SDDM and KWin need, and a text login
# must remain on the other terminals.
has_text "$root/elements/custom/kde-config.bst" "sddm.service.d/kmscon.conf"
preset="$root/files/kde-config/usr/lib/systemd/system-preset/50-plasma.preset"
has_line "$preset" "disable kmsconvt@.service"
has_line "$preset" "enable getty@.service"

# Plasma adds /etc/xdg only to an empty XDG_CONFIG_DIRS, so the profile script
# must keep it, or administrator settings and locks are ignored.
profile=/usr/share/kde-settings/kde-profile/default/xdg
env_script="$root/files/kde-config/etc/xdg/plasma-workspace/env/kde-settings.sh"
# The child sh expands these, not this script.
# shellcheck disable=SC2016
got=$(env -u XDG_CONFIG_DIRS sh -c '. "$1"; echo "$XDG_CONFIG_DIRS"' sh "$env_script")
[ "$got" = "$profile:/etc/xdg" ] || fail "$env_script drops /etc/xdg: $got"
# shellcheck disable=SC2016
got=$(XDG_CONFIG_DIRS=/opt/xdg sh -c '. "$1"; echo "$XDG_CONFIG_DIRS"' sh "$env_script")
[ "$got" = "$profile:/opt/xdg" ] || fail "$env_script loses the existing value: $got"

# The main settings.
globals="$root/files/kde-config/$xdg/kdeglobals"
has_line "$globals" "LookAndFeelPackage=$theme"
has_line "$globals" "SingleClick=false"
has_line "$files/$xdg/kwinrc" "EnablePrimarySelection=false"
has_line "$files/$xdg/krunnerrc" "FreeFloating=true"
has_line "$files/$xdg/krunnerrc" "bazaarrunnerEnabled=true"
has_line "$files/$xdg/kicker-extra-favoritesrc" "IgnoreDefaults=true"
has_text "$files/$xdg/kicker-extra-favoritesrc" "Prepend=preferred://browser;systemsettings.desktop;org.kde.dolphin.desktop;org.kde.kate.desktop;org.kde.konsole.desktop;io.github.kolunmi.Bazaar.desktop"
themes="$share/plasma/look-and-feel"
has_line "$themes/$theme/contents/defaults" "ColorScheme=BreezeDark"
has_line "$themes/io.github.danathar.dakotakdelight.desktop/contents/defaults" "ColorScheme=BreezeLight"

python3 - "$root" <<'PY'
import configparser
import json
import pathlib
import re
import sys

root = pathlib.Path(sys.argv[1])
files = root / "files/aurora-setup"
share = files / "usr/share"
themes = share / "plasma/look-and-feel"


def pinned(path):
    found = re.search(r'writeConfig\("launchers", \[(.*?)\]', path.read_text(), re.S)
    return re.findall(r'"(.+?)"', found[1])


# Both themes, and a panel added later, pin the programs the boot test expects.
expected = ["preferred://browser", "applications:io.github.kolunmi.Bazaar.desktop",
            "applications:org.kde.konsole.desktop", "preferred://filemanager"]
layouts = sorted(themes.glob("*/contents/layouts/*.js"))
assert len(layouts) == 2, layouts
for path in [*layouts, *themes.glob("org.kde.breeze.desktop/contents/plasmoidsetupscripts/*icontasks.js")]:
    assert pinned(path) == expected, f"{path} pins {pinned(path)}"
for path in themes.glob("*/metadata.json"):
    plugin = json.loads(path.read_text())["KPlugin"]
    assert plugin["Id"] == path.parent.name, f"{path}: wrong Id"
    assert "Aurora" not in plugin["Name"] + plugin["Description"], f"{path} is named after Aurora"

# The two lists of default programs agree.
preinstall = configparser.ConfigParser()
preinstall.read(share / "flatpak/preinstall.d/dakota-kde.preinstall")
apps = {name.removeprefix("Flatpak Preinstall ") for name in preinstall.sections()}
brewfile = (share / "ublue-os/homebrew/system-flatpaks.Brewfile").read_text()
listed = set(re.findall(r'^flatpak "(.+)"$', brewfile, re.M))
assert apps - listed == {"org.freedesktop.Platform.VAAPI.Intel"} and listed <= apps, apps ^ listed

# A default program must be installed: from that list, or in the image.
in_image = {"org.kde.kate", "org.kde.dolphin"}
defaults = share / "kde-settings/kde-profile/default/xdg/mimeapps.list"
for line in defaults.read_text().splitlines()[1:]:
    app = line.split("=")[1].removesuffix(".desktop")
    assert app in apps | in_image, f"{defaults}: {app} is not installed"

# Every file declared as replacing one of Bluefin's is shipped, and no file here
# is about updates, signing or permissions.
element = (root / "elements/custom/aurora-setup.bst").read_text()
for path in re.findall(r"^      - (/\S+)$", element, re.M):
    assert (files / path[1:]).is_file(), f"{path} is whitelisted but not shipped"
for path in files.rglob("*"):
    name = str(path.relative_to(files))
    assert not re.search(r"containers|sudoers|polkit|bootc|uupd|cosign|/pki/", name), f"{name} must stay Dakota's"

# Only the licence notice, the theme authors and comments may name Aurora.
for path in files.rglob("*"):
    if not path.is_file() or "licenses" in path.parts:
        continue
    for line in path.read_text().splitlines():
        if re.search("aurora", line, re.I) and not line.startswith("#"):
            assert '"Name": "Dakota KDE and Aurora contributors"' in line, f"{path} names Aurora: {line}"
        assert "getaurora" not in line and "get-aurora-dev" not in line, f"{path} links to Aurora: {line}"
notice = (share / "licenses/aurora-common/NOTICE").read_text()
for path in re.findall(r"^  (/\S+)$", notice, re.M):
    assert (files / path[1:]).exists(), f"NOTICE lists {path}, which is not there"
PY
has_text "$share/licenses/aurora-common/LICENSE" "Apache License"
has_text "$root/README.md" "files/aurora-setup/usr/share/licenses/aurora-common/NOTICE"

# The page lists every program that this image builds itself.
for name in KSystemLog Oxygen "Plasma Firewall" "browser integration" Kate fish; do
    has_text "$root/docs/aurora.md" "$name"
done

# The scripts parse. just is there in CI, not on every computer.
for script in "$files/usr/bin/boot-to-windows" "$files/usr/libexec/ublue-brew-trust-brewfile" \
    "$share/ublue-os/bling/env.sh"; do
    bash -n "$script" || fail "$script does not parse"
done
for script in "$files/usr/bin/boot-to-windows" "$files/usr/libexec/ublue-brew-trust-brewfile"; do
    [ -x "$script" ] || fail "$script is not executable"
done
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# boot-to-windows restarts into the Windows entry. Without one, or when the
# firmware refuses it, the computer must not restart.
mkdir "$tmp/bin"
cat > "$tmp/bin/efibootmgr" <<'EOF'
#!/usr/bin/env bash
if [ $# -eq 0 ]; then printf '%s\n' "$ENTRIES"; exit; fi
echo "efibootmgr $*" >> "$CALLS"
[ -z "${REFUSES:-}" ]
EOF
cat > "$tmp/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$CALLS"
EOF
chmod +x "$tmp/bin/"*
boot_to_windows() { # what efibootmgr lists
    : > "$tmp/calls"
    PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" ENTRIES="$1" bash "$files/usr/bin/boot-to-windows" 2> "$tmp/err"
}
linux=$'BootCurrent: 0001\nBootOrder: 0001,001A\nBoot0001* Linux Boot Manager'
windows="$linux"$'\nBoot001A* Windows Boot Manager'
boot_to_windows "$windows" || fail "boot-to-windows fails with a Windows entry"
[ "$(paste -sd, "$tmp/calls")" = "efibootmgr -q -n 001A,systemctl reboot" ] \
    || fail "boot-to-windows runs: $(paste -sd, "$tmp/calls")"
if boot_to_windows "$linux"; then fail "boot-to-windows passes without a Windows entry"; fi
[ ! -s "$tmp/calls" ] || fail "boot-to-windows without a Windows entry runs: $(paste -sd, "$tmp/calls")"
grep -qF "Cannot find a Windows entry" "$tmp/err" || fail "boot-to-windows does not say what is missing"
if REFUSES=1 boot_to_windows "$windows"; then fail "boot-to-windows ignores a refused entry"; fi
if grep -q reboot "$tmp/calls"; then fail "boot-to-windows restarts although the entry was refused"; fi

if command -v just >/dev/null; then
    # As in Bluefin's 00-entry.just: this file first, then the shared recipes.
    cat > "$tmp/shared.just" <<'EOF'
alias rollback-helper := rebase-helper
bluefin-cli:
    @echo shared
rebase-helper:
    @echo shared
report *args:
    @echo shared
update:
    @echo shared
EOF
    mkdir "$tmp/deep"
    printf 'import "%s"\n' "$tmp/shared.just" > "$tmp/deep/common.just"
    printf 'set allow-duplicate-recipes\nimport "%s"\nimport "%s"\n' \
        "$share/ublue-os/just/90-distro.just" "$tmp/deep/common.just" > "$tmp/entry.just"
    commands=$(just --justfile "$tmp/entry.just" --summary)
    for name in dakota-cli bbrew install-fonts toggle-tailscale rebase-helper file-issue changelogs update; do
        [[ " $commands " == *" $name "* ]] || fail "ujust does not list $name: $commands"
    done
    for name in bluefin-cli bluefin-apps confirm verify report device-info toggle-session-switch; do
        [[ " $commands " != *" $name "* ]] || fail "ujust lists $name"
    done
    said=$(just --justfile "$tmp/entry.just" report 2>/dev/null)
    [[ "$said" == *"ujust file-issue"* ]] || fail "ujust report runs the shared recipe: $said"
fi

has_text "$root/.github/workflows/e2e.yml" "tests/aurora-setup.test.sh"
echo ok
