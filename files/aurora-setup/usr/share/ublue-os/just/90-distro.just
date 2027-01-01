# vim: set ft=make :
# This image's own commands. 00-entry.just imports this file first, so a recipe
# here replaces the one of the same name from Bluefin or Dakota.

# Turn the enhanced terminal on or off and install its programs with Homebrew
[group('System')]
[no-exit-message]
dakota-cli:
    @ublue-bling
    brew bundle --file=/usr/share/ublue-os/homebrew/cli.Brewfile

# Install fonts for programming with Homebrew
[group('System')]
install-fonts:
    brew bundle --file=/usr/share/ublue-os/homebrew/fonts-dev.Brewfile

# Choose a set of programs to install with Homebrew
[group('Apps')]
bbrew:
    #!/usr/bin/bash
    set -euo pipefail
    if ! command -v bbrew &>/dev/null; then
        gum confirm "Bold Brew is not installed, would you like to install it?" || exit 0
        brew install bbrew
    fi
    cd /usr/share/ublue-os/homebrew
    files=(*.Brewfile)
    chosen="$(gum choose "${files[@]%.Brewfile}")" || exit 0
    brewfile="$PWD/${chosen}.Brewfile"
    /usr/libexec/ublue-brew-trust-brewfile "$brewfile"
    bbrew -f "$brewfile"

# Turn Tailscale on or off
[group('System')]
toggle-tailscale:
    #!/usr/bin/bash
    set -euo pipefail
    if systemctl is-enabled --quiet tailscaled.service; then
        gum confirm "Tailscale is on. Turn it off?" || exit 0
        sudo systemctl disable --now tailscaled.service
        echo "Tailscale is off."
    else
        gum confirm "Tailscale is off. Turn it on?" || exit 0
        sudo systemctl enable --now tailscaled.service
        echo "Tailscale is on. The first time, run: sudo tailscale up"
    fi

# Add "Boot to Windows" to the start menu
[group('System')]
configure-boot-to-windows:
    #!/usr/bin/bash
    set -euo pipefail
    entry=io.github.danathar.dakotakde.boot-to-windows.desktop
    apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
    mkdir -p "$apps"
    sed 's/^Hidden=true$/Hidden=false/' "/usr/share/applications/$entry" > "$apps/$entry"
    echo "Added \"Boot to Windows\" to the start menu."

# Roll back to the system from before the last update
[group('System')]
rebase-helper:
    #!/usr/bin/bash
    set -euo pipefail
    gum confirm "Start the previous system at the next restart?" || exit 0
    sudo bootc rollback
    if gum confirm "Restart now?"; then
        systemctl reboot
    fi

# Show the latest changes to this image
changelogs:
    #!/usr/bin/bash
    set -euo pipefail
    curl -fsSL "https://api.github.com/repos/danathar/dakota-kde/commits?per_page=20" \
        | jq -r '.[].commit | "\(.committer.date[:10])  \(.message | split("\n")[0])"'

# Report a problem with this image in your browser
file-issue:
    #!/usr/bin/bash
    url="https://github.com/danathar/dakota-kde/issues/new"
    xdg-open "$url" 2>/dev/null || echo "Could not open a browser. Visit: $url"

# The old name of dakota-cli, which Bluefin's documentation uses.
[private]
bluefin-cli:
    @ujust dakota-cli

# The rest work on Bluefin's issues, report program or gaming images. They are
# hidden here and say what to use instead.

[private]
bluefin-apps:
    @echo "Use: ujust install-system-flatpaks"

[private]
confirm *args:
    @echo "This works on Bluefin's issues only. Use: ujust file-issue"

[private]
verify *args:
    @echo "This works on Bluefin's issues only. Use: ujust file-issue"

[private]
report *args:
    @echo "This reports to Bluefin only. Use: ujust file-issue"

[private]
device-info:
    @echo "This reports to Bluefin only. Use: ujust file-issue"

[private]
toggle-session-switch:
    @echo "This image has no Gaming Mode."
