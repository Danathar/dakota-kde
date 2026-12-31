#!/usr/bin/env bash
# Move include/kernel.yml to the newest point releases of the kernel series and
# the OpenZFS series that it is on (7.3 and 2.4). An OpenZFS release that does
# not support the kernel series is skipped. Prints what moved; exits 0 with no
# change if both are current. Changing the series is a change by hand.
#
# Needs: gh (authenticated), curl, sha256sum, tar.
set -euo pipefail
cd "$(dirname "$0")/.."

FILE=include/kernel.yml
fail() { echo "update-kernel: $*" >&2; exit 1; }
pinned() { sed -n "s/^  $1: \"\(.*\)\"\$/\1/p" "$FILE"; }
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n' "$1" "$2" | sort -V | tail -n1)" = "$1" ]; }

linux=$(pinned linux-version)
zfs=$(pinned zfs-version)
[[ "$linux" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ && "$zfs" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "cannot read the versions in $FILE"
series=$(cut -d. -f1,2 <<<"$linux")
zfs_series=${zfs%.*}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
moved=()
edits=()

# kernel.org lists the SHA-256 of every release.
curl -fsSL "https://www.kernel.org/pub/linux/kernel/v${series%%.*}.x/sha256sums.asc" > "$tmp/linux"
latest=$(sed -nE "s/^([0-9a-f]{64})  linux-(${series//./[.]}\.[0-9]+)\.tar\.xz\$/\2 \1/p" "$tmp/linux" | sort -V | tail -n1)
[ -n "$latest" ] || fail "kernel.org lists no Linux ${series} release"
read -r version digest <<<"$latest"
if newer "$version" "$linux"; then
    moved+=("Linux ${linux} -> ${version}")
    edits+=(-e "s/^(  linux-version:).*/\1 \"${version}\"/" -e "s/^(  linux-sha256:).*/\1 \"${digest}\"/")
fi

gh api "repos/openzfs/zfs/releases?per_page=100" --jq '
    .[] | select(.draft or .prerelease | not) | .assets[] | "\(.name) \(.digest // "")"' > "$tmp/zfs"
latest=$(sed -nE "s/^zfs-(${zfs_series//./[.]}\.[0-9]+)\.tar\.gz sha256:([0-9a-f]{64})\$/\1 \2/p" "$tmp/zfs" | sort -V | tail -n1)
[ -n "$latest" ] || fail "GitHub lists no OpenZFS ${zfs_series} release"
read -r version digest <<<"$latest"
if newer "$version" "$zfs"; then
    curl -fsSL -o "$tmp/zfs.tar.gz" \
        "https://github.com/openzfs/zfs/releases/download/zfs-${version}/zfs-${version}.tar.gz"
    sha256sum --check --status <<<"${digest}  $tmp/zfs.tar.gz" || fail "the OpenZFS ${version} download is damaged"
    maximum=$(tar -xzOf "$tmp/zfs.tar.gz" "zfs-${version}/META" | sed -n 's/^Linux-Maximum:[[:space:]]*//p')
    [ -n "$maximum" ] || fail "OpenZFS ${version} does not say which kernels it supports"
    if newer "$series" "$maximum"; then
        echo "update-kernel: OpenZFS ${version} does not support Linux ${series}, staying on ${zfs}" >&2
    else
        moved+=("OpenZFS ${zfs} -> ${version}")
        edits+=(-e "s/^(  zfs-version:).*/\1 \"${version}\"/" -e "s/^(  zfs-sha256:).*/\1 \"${digest}\"/")
    fi
fi

if [ "${#moved[@]}" -eq 0 ]; then
    echo "update-kernel: already at Linux ${linux} and OpenZFS ${zfs}"
    exit 0
fi
sed -i -E "${edits[@]}" "$FILE"
summary=$(printf ', %s' "${moved[@]}")
echo "update-kernel: ${summary#, }"
