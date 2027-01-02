#!/usr/bin/env bash
# Move every part of KDE Plasma to the newest bug-fix release of its series, or,
# if the image already has that, to the newest release of all. The parts are
# the tarballs in patches/tromso/plasma-release.patch and elements/custom/. The
# checksums are the ones KDE publishes. Prints the versions; exits 0 with no
# change if already there.
#
# Needs: curl, sha256sum, tar, xz.
set -euo pipefail
cd "$(dirname "$0")/.."

SITE=https://download.kde.org/stable/plasma
FILES=(patches/tromso/plasma-release.patch elements/custom/*.bst)
# A third number of 80 or more marks a development, beta or candidate version.
RELEASE='[0-9]+\.[0-9]+\.[1-7]?[0-9]'
fail() { echo "update-plasma: $*" >&2; exit 1; }
newest() { sort -uV | tail -n1; }

pins=$(grep -hoE 'plasma/[0-9][0-9.]*/[a-z0-9.-]+\.tar\.xz$' "${FILES[@]}" | sort -u) || fail "no Plasma tarballs found"
current=$(cut -d/ -f2 <<<"$pins" | sort -u)
[[ "$current" =~ ^${RELEASE}$ ]] || fail "the parts are not all from one release: ${current//$'\n'/ }"

releases=$(curl -fsSL "$SITE/" | grep -oE "href=\"${RELEASE}/\"" | grep -oE "$RELEASE") || fail "KDE lists no Plasma release"
series=${current%.*}
version=$(grep -E "^${series//./[.]}[.]" <<<"$releases" | newest || true)
if [ -z "$version" ] || [ "$(printf '%s\n' "$current" "$version" | newest)" = "$current" ]; then
    version=$(newest <<<"$releases")
fi
if [ "$(printf '%s\n' "$current" "$version" | newest)" = "$current" ]; then
    echo "update-plasma: already at Plasma ${current}"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

edits=()
while read -r pin; do
    name=$(basename "$pin" "-${current}.tar.xz")
    file="${name}-${version}.tar.xz"
    line=$(curl -fsSL "$SITE/${version}/${file}.sha256") || fail "Plasma ${version} has no checksum for ${name}"
    format="^([0-9a-f]{64}) [ *]${file}\$"
    [[ "$line" =~ $format ]] || fail "cannot read the checksum of ${file}"
    digest=${BASH_REMATCH[1]}
    [ "$name" != kdeplasma-addons ] || addons=$digest
    # The checksum is on the line after the address.
    edits+=(-e "\\#plasma/${current//./[.]}/${name}-${current//./[.]}[.]tar[.]xz\$#{s#${current//./[.]}#${version}#g;n;s#(ref: ).*#\\1${digest}#}")
done <<<"$pins"

# The patch also lists the Rust packages of one part. They rarely change.
lockfile() { # version
    tar -xJOf "$tmp/$1" "kdeplasma-addons-$1/kdeds/kameleon/qmk/kameleon-qmk-helper/Cargo.lock"
}
for v in "$current" "$version"; do
    curl -fsSL -o "$tmp/$v" "$SITE/$v/kdeplasma-addons-$v.tar.xz"
done
sha256sum --check --status <<<"${addons:-none}  $tmp/$version" || fail "the kdeplasma-addons ${version} download is damaged"
before=$(lockfile "$current")
after=$(lockfile "$version")
[ "$before" = "$after" ] \
    || fail "kdeplasma-addons ${version} needs other Rust packages: update its list in ${FILES[0]} by hand"

sed -i -E "${edits[@]}" "${FILES[@]}"
echo "update-plasma: ${current} -> ${version}"
