#!/usr/bin/env bash
# Move elements/kde.bst to the newest commit of tuna-os/tromso (KDE Plasma)
# whose own scheduled image build on `main` succeeded. Prints the commit;
# exits 0 with no change if already there.
#
# Needs: gh (authenticated), curl, sha256sum.
set -euo pipefail
cd "$(dirname "$0")/.."

UPSTREAM=${KDE_REPO:-tuna-os/tromso}
BRANCH=${KDE_BRANCH:-main}

# Tromso does not build on a push. Its daily scheduled run builds the image.
sha=$(gh api \
    "repos/${UPSTREAM}/actions/workflows/build-tromso-multirunner.yml/runs?branch=${BRANCH}&event=schedule&status=success&per_page=1" \
    --jq '.workflow_runs[0].head_sha // empty')
if ! [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    echo "update-kde: no successful scheduled build on ${UPSTREAM}@${BRANCH}" >&2
    exit 1
fi

current=$(sed -n 's#^ *url: *https://github.com/[^/]*/[^/]*/archive/\([0-9a-f]\{40\}\)\.tar\.gz#\1#p' elements/kde.bst)
if [ "$current" = "$sha" ]; then
    echo "update-kde: already at ${UPSTREAM}@${sha}"
    exit 0
fi

url="https://github.com/${UPSTREAM}/archive/${sha}.tar.gz"
digest=$(curl -fsSL "$url" | sha256sum | cut -d' ' -f1)
sed -i -E \
    -e "s#^( *url: *).*#\1${url}#" \
    -e "s#^( *ref:).*#\1 ${digest}#" \
    elements/kde.bst
echo "update-kde: ${current:-none} -> ${sha}"
