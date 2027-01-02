#!/usr/bin/env bash
# Every part of KDE Plasma is pinned to one released version,
# scripts/update-plasma.sh moves them together or not at all, and the weekly
# workflow merges only what `Image gate` has checked.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
patch=patches/tromso/plasma-release.patch

# The real files. A development version has no tarball in KDE's stable folder,
# and its third number is 80 or more.
grep -qxF "  path: $patch" "$root/elements/kde.bst" || fail "elements/kde.bst does not use $patch"
pins=$(cd "$root" && grep -hoE '^(\+  url: kde_cdn:|    url: https://download\.kde\.org/stable/)plasma/.*' "$patch" elements/custom/*.bst)
version=$(sed -nE 's#.*plasma/([^/]*)/.*#\1#p' <<<"$pins" | sort -u)
[[ "$version" =~ ^6\.[0-9]+\.[1-7]?[0-9]$ ]] || fail "Plasma is not one released version: $version"
if grep -vE "/[a-z0-9-]+-${version//./[.]}\.tar\.xz$" <<<"$pins"; then
  fail "a part of Plasma is not from $version"
fi
# Each snapshot that the patch takes out has a release in its place.
parts=$(sed -nE 's#^-  url: kde:plasma/(.*)\.git$#\1#p' "$root/$patch")
for name in plasma-workspace plasma-desktop kwin libplasma; do
  grep -qxF "$name" <<<"$parts" || fail "$patch leaves the snapshot of $name in place"
done
for name in $parts; do
  grep -qxF "+  url: kde_cdn:plasma/$version/$name-$version.tar.xz" "$root/$patch" || fail "$name has no release"
done
if grep -E '^\+.*url: kde:plasma/' "$root/$patch"; then fail "$patch adds a snapshot"; fi
for name in oxygen plasma-firewall plasma-browser-integration polkit-kde-agent-1; do
  grep -qE "/$name-${version//./[.]}\.tar\.xz$" <<<"$pins" || fail "$name is not from $version"
done

# A copy of the real files, moved with a made-up download site.
mkdir -p "$tmp/bin" "$tmp/r/scripts" "$tmp/r/patches/tromso" "$tmp/r/elements/custom" "$tmp/before"
cp "$root/scripts/update-plasma.sh" "$tmp/r/scripts/"
cat > "$tmp/bin/curl" <<'C'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out=$2; shift ;;
    https://*) url=$1 ;;
  esac
  shift
done
file=${url##*/}
case "$url" in
  https://download.kde.org/stable/plasma/) cat "$DATA/index" ;;
  *"/${MISSING:-none}"-*) exit 22 ;;
  *.sha256)
    if [ "${file#kdeplasma-addons-}" != "$file" ]; then
      sum=$(sha256sum < "$DATA/${file%.sha256}" | cut -d' ' -f1)
    else
      sum=$(sha256sum <<<"$file" | cut -d' ' -f1)
    fi
    echo "$sum  ${file%.sha256}" ;;
  */kdeplasma-addons-*.tar.xz) cp "$DATA/$file" "$out" ;;
  *) exit 22 ;;
esac
C
chmod +x "$tmp/bin/curl"
export DATA="$tmp"

addons() { # version, Rust packages
  local dir="$tmp/src/kdeplasma-addons-$1/kdeds/kameleon/qmk/kameleon-qmk-helper"
  mkdir -p "$dir"
  echo "$2" > "$dir/Cargo.lock"
  tar -cJf "$tmp/kdeplasma-addons-$1.tar.xz" -C "$tmp/src" "kdeplasma-addons-$1"
}
site() { printf '<a href="%s/">x</a>\n' "$@" > "$tmp/index"; }
pin() { # version
  cp "$root/$patch" "$tmp/r/patches/tromso/"
  cp "$root"/elements/custom/*.bst "$tmp/r/elements/custom/"
  sed -i "/plasma\/${version//./[.]}\//s/${version//./[.]}/$1/g" "$tmp/r/$patch" "$tmp"/r/elements/custom/*.bst
  rm -rf "$tmp/before"
  cp -r "$tmp/r" "$tmp/before"
}
update() { PATH="$tmp/bin:$PATH" "$tmp/r/scripts/update-plasma.sh" > "$tmp/out" 2> "$tmp/err"; }
unchanged() { diff -r "$tmp/before" "$tmp/r" || fail "$1 changed a file"; }
says() { grep -qxF "update-plasma: $1" "$tmp/out" || fail "unexpected output: $(cat "$tmp/out" "$tmp/err")"; }
must_fail() { # what
  if update; then fail "$1 must fail"; fi
  unchanged "$1"
}
for v in 6.8.4 6.8.5 6.8.10 6.9.0; do addons "$v" same; done

# Nothing newer. Development versions do not count.
pin 6.8.10
site 6.8.9 6.8.10 6.8.80 6.9.90
update || fail "$(cat "$tmp/err")"
says "already at Plasma 6.8.10"
unchanged "a current version"

# A bug-fix release comes before a new series, and moves every part.
pin 6.8.4
site 6.8.4 6.8.5 6.8.10 6.9.0
update || fail "$(cat "$tmp/err")"
says "6.8.4 -> 6.8.10"
if grep -rn 'plasma/6\.8\.4/' "$tmp/r"; then fail "a part stayed on the old version"; fi
checked=0
while read -r file name; do
  sum=$(sha256sum <<<"$name-6.8.10.tar.xz.sha256" | cut -d' ' -f1)
  [ "$name" != kdeplasma-addons ] || sum=$(sha256sum < "$tmp/$name-6.8.10.tar.xz" | cut -d' ' -f1)
  grep -A1 "/$name-6\.8\.10\.tar\.xz$" "$file" | grep -qE "ref: $sum$" || fail "$name has the wrong checksum"
  checked=$((checked + 1))
done < <(grep -roE '/[a-z0-9-]+-6\.8\.10\.tar\.xz$' "$tmp/r" | sed -E 's#^(.*):/(.*)-6\.8\.10\.tar\.xz$#\1 \2#')
[ "$checked" = "$(wc -l <<<"$pins")" ] || fail "$checked parts moved"
# Only the addresses and the checksums differ, so the patch still applies.
if diff -r "$tmp/before" "$tmp/r" | grep '^[<>]' | grep -vE '^[<>] \+?  +(url|ref): '; then
  fail "more than the pins changed"
fi

# At the end of a series, the next one.
pin 6.8.10
update || fail "$(cat "$tmp/err")"
says "6.8.10 -> 6.9.0"

# Anything unexpected fails and changes nothing.
pin 6.8.4
MISSING=union must_fail "a release without one of the parts"
MISSING=plasma must_fail "a release without plasma-workspace"
addons 6.8.10 changed
must_fail "a release with other Rust packages"
addons 6.8.10 same
echo '<html></html>' > "$tmp/index"
must_fail "an empty list of releases"
site 6.8.10
sed -i '/kwin-6/s/6\.8\.4/6.8.3/g' "$tmp/r/$patch"
cp "$tmp/r/$patch" "$tmp/before/$patch"
must_fail "parts from two releases"

# The workflow starts the build before it turns on auto-merge, on a day of its
# own.
workflow="$root/.github/workflows/update-plasma.yml"
steps=$(grep -nE 'scripts/update-plasma\.sh|gh workflow run build\.yml --ref auto/update-plasma|gh pr merge auto/update-plasma --auto' "$workflow" \
  | sed -E 's/^[0-9]+:.*(update-plasma\.sh|workflow run|pr merge).*/\1/' | paste -sd, -)
[ "$steps" = 'update-plasma.sh,workflow run,pr merge' ] || fail "update-plasma.yml runs: $steps"
days=$(sed -nE "s/^ +- cron: '[0-9]+ [0-9]+ \* \* ([0-6])'$/\1/p" "$root"/.github/workflows/update-{dakota,kernel,kde,plasma}.yml)
[ "$(sort -u <<<"$days" | wc -l)" = 4 ] || fail "two updates run on the same day"

echo ok
