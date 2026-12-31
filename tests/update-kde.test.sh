#!/usr/bin/env bash
# scripts/update-kde.sh moves elements/kde.bst only to a Tromso commit whose
# own build passed, and update-kde.yml builds the update and merges it only
# through the Image gate.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$tmp/bin" "$tmp/r/scripts" "$tmp/r/elements"
cp "$root/scripts/update-kde.sh" "$tmp/r/scripts/"
cat >"$tmp/bin/gh" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CALL_LOG/gh"
printf '%s\n' "${GH_SHA:-}"
EOS
cat >"$tmp/bin/curl" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CALL_LOG/curl"
[ -z "${CURL_FAILS:-}" ] || exit 22
printf 'archive contents\n'
EOS
cat >"$tmp/bin/sha256sum" <<'EOS'
#!/usr/bin/env bash
cat >/dev/null
printf '%s  -\n' "$DIGEST"
EOS
chmod +x "$tmp/bin/"*
export LATEST=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export OLD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
export DIGEST=dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd
export CALL_LOG="$tmp" PATH="$tmp/bin:$PATH"

# This repository's own kde.bst, pinned to $1.
kde=$tmp/r/elements/kde.bst
set_kde() {
  sed -E "s#/archive/[0-9a-f]{40}\.tar\.gz#/archive/$1.tar.gz#" "$root/elements/kde.bst" >"$kde"
  grep -qF "/archive/$1.tar.gz" "$kde" || fail "elements/kde.bst is not pinned to a commit"
  cp "$kde" "$tmp/before"
}
run_update() { "$tmp/r/scripts/update-kde.sh"; }

# Already there: no change and no download.
set_kde "$LATEST"
export GH_SHA=$LATEST
run_update >/dev/null
cmp -s "$tmp/before" "$kde" || fail "already-current pin changed"
[ ! -e "$tmp/curl" ] || fail "curl ran for an already-current pin"

# A newer build: only the url and the ref change.
set_kde "$OLD"
out=$(run_update)
[ "$out" = "update-kde: $OLD -> $LATEST" ] || fail "unexpected output: $out"
url=https://github.com/tuna-os/tromso/archive/$LATEST.tar.gz
grep -qxF "  url: $url" "$kde" || fail "kde.bst lacks the new url"
grep -qxF "  ref: $DIGEST" "$kde" || fail "kde.bst lacks the new ref"
grep -qF "$url" "$tmp/curl" || fail "curl was not called for the updated archive"
diff <(grep -vE '^  (url|ref): ' "$tmp/before") <(grep -vE '^  (url|ref): ' "$kde") ||
  fail "more than the pin changed in kde.bst"

# It asks for Tromso's image build on main, and only for runs that passed.
for want in repos/tuna-os/tromso/actions/workflows/build-tromso-multirunner.yml/runs \
  branch=main event=schedule status=success; do
  grep -qF "$want" "$tmp/gh" || fail "the Tromso build query lacks $want"
done

# No build that passed, or a failed download: an error and no change.
set_kde "$OLD"
for sha in '' not-a-sha; do
  export GH_SHA=$sha
  if run_update >/dev/null 2>&1; then fail "accepted '$sha' as a commit"; fi
  cmp -s "$tmp/before" "$kde" || fail "a missing build changed kde.bst"
done
export GH_SHA=$LATEST
if CURL_FAILS=1 run_update >/dev/null 2>&1; then fail "ignored a failed download"; fi
cmp -s "$tmp/before" "$kde" || fail "a failed download changed kde.bst"

# Both update workflows build the branch themselves, then leave the merge to
# auto-merge, which waits for the Image gate. They run on different days, so
# each update is built with the other one settled.
days=
for name in dakota kde; do
  workflow=$root/.github/workflows/update-$name.yml
  grep -qF "scripts/update-$name.sh" "$workflow" || fail "$workflow does not run its script"
  build=$(grep -nxF "          gh workflow run build.yml --ref auto/update-$name" "$workflow" | cut -d: -f1)
  merge=$(grep -nxF "          gh pr merge auto/update-$name --auto --squash" "$workflow" | cut -d: -f1)
  [ -n "$build" ] || fail "$workflow does not start the build"
  [ -n "$merge" ] || fail "$workflow does not turn on auto-merge"
  [ "$build" -lt "$merge" ] || fail "$workflow turns on auto-merge before it starts the build"
  [ "$(grep -c 'gh pr merge' "$workflow")" = 1 ] || fail "$workflow merges in another way too"
  day=$(sed -nE "s/^ +- cron: '[0-9]+ [0-9]+ \* \* ([0-6])'$/\1/p" "$workflow")
  [ -n "$day" ] || fail "$workflow is not weekly"
  days+="$day "
done
read -r dakota_day kde_day <<<"$days"
[ "$dakota_day" != "$kde_day" ] || fail "Dakota and KDE are updated on the same day"

echo ok
