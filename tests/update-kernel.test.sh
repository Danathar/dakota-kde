#!/usr/bin/env bash
# scripts/update-kernel.sh moves the kernel and OpenZFS within their series and
# refuses anything else, the image is built from the pinned pair, and the
# weekly workflow merges only what `Image gate` has checked.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
sha() { printf '%064d' "$1"; }

mkdir -p "$tmp/bin" "$tmp/r/scripts" "$tmp/r/include"
cp "$root/scripts/update-kernel.sh" "$tmp/r/scripts/"
pins="$tmp/r/include/kernel.yml"

cat > "$tmp/bin/gh" <<'G'
#!/usr/bin/env bash
cat "$DATA/releases"
G
cat > "$tmp/bin/curl" <<'C'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out=$2; shift ;;
    https://*) url=$1 ;;
  esac
  shift
done
echo "$url" >> "$DATA/urls"
case "$url" in
  https://www.kernel.org/pub/linux/kernel/v7.x/sha256sums.asc) cat "$DATA/kernels" ;;
  https://github.com/openzfs/zfs/releases/download/*) cp "$DATA/zfs.tar.gz" "$out" ;;
  *) exit 22 ;;
esac
C
chmod +x "$tmp/bin/"*
export DATA="$tmp"

pin() { # linux, zfs
  cat > "$pins" <<P
variables:
  linux-version: "$1"
  linux-sha256: "$(sha 1)"
  zfs-version: "$2"
  zfs-sha256: "$(sha 2)"
P
  cp "$pins" "$tmp/before"
}
zfs_release() { # version, newest supported kernel
  mkdir -p "$tmp/src/zfs-$1"
  printf 'Meta:          1\nLinux-Maximum: %s\nLinux-Minimum: 4.18\n' "$2" > "$tmp/src/zfs-$1/META"
  tar -czf "$tmp/zfs.tar.gz" -C "$tmp/src" "zfs-$1"
  zfs_sha=$(sha256sum "$tmp/zfs.tar.gz" | cut -d' ' -f1)
  {
    echo "zfs-2.5.1.tar.gz sha256:$(sha 8)"
    echo "zfs-2.4.9.tar.gz sha256:$(sha 7)"
    echo "zfs-$1.tar.gz.asc sha256:$(sha 5)"
    echo "zfs-$1.tar.gz sha256:$zfs_sha"
    echo "zfs-2.3.40.tar.gz sha256:$(sha 6)"
  } > "$tmp/releases"
}
kernels() { # versions
  echo '-----BEGIN PGP SIGNED MESSAGE-----'
  for v in "$@"; do
    echo "$(sha "${v##*.}")  linux-$v.tar.gz"
    echo "$(sha "1${v##*.}")  linux-$v.tar.xz"
    echo "$(sha "1${v##*.}")  patch-$v.xz"
  done
}
update() { (cd "$tmp/r" && PATH="$tmp/bin:$PATH" scripts/update-kernel.sh) > "$tmp/out" 2> "$tmp/err"; }
updated() { update || { cat "$tmp/err"; fail "the update failed"; }; }
has() { grep -qxF "  $1: \"$2\"" "$pins" || { cat "$pins"; fail "$1 is not $2"; }; }
unchanged() { cmp -s "$tmp/before" "$pins" || { cat "$pins"; fail "$1 changed the versions"; }; }

# Both move to the newest release of their series, by number and not by letter.
kernels 7.2.30 7.3.9 7.3.12 7.3.10 7.4.2 > "$tmp/kernels"
zfs_release 2.4.10 7.3
pin 7.3.9 2.4.5
updated
has linux-version 7.3.12
has linux-sha256 "$(sha 112)"
has zfs-version 2.4.10
has zfs-sha256 "$zfs_sha"
grep -qxF 'update-kernel: Linux 7.3.9 -> 7.3.12, OpenZFS 2.4.5 -> 2.4.10' "$tmp/out" \
  || { cat "$tmp/out"; fail "wrong summary"; }

# Current: no change and no ZFS download.
cp "$pins" "$tmp/before"
: > "$tmp/urls"
updated
unchanged "an update with nothing new"
if grep -q github.com "$tmp/urls"; then fail "downloaded a ZFS release that is already pinned"; fi

# Never backwards.
pin 7.3.20 2.4.20
updated
unchanged "an older release"

# A ZFS release that does not support the kernel series stays out. The kernel
# still moves.
zfs_release 2.4.10 7.2
pin 7.3.9 2.4.5
updated
has linux-version 7.3.12
has zfs-version 2.4.5
has zfs-sha256 "$(sha 2)"

# Anything unexpected fails and changes nothing, the kernel included.
must_fail() { # what
  if update; then fail "$1 must fail"; fi
  unchanged "$1"
}
pin 7.3.9 2.4.5
zfs_release 2.4.10 7.3
echo damaged >> "$tmp/zfs.tar.gz"
must_fail "a damaged ZFS download"
zfs_release 2.4.10 ''
must_fail "a ZFS release that names no newest kernel"
echo "zfs-2.4.10.tar.gz " > "$tmp/releases"
must_fail "a ZFS release without a checksum"
zfs_release 2.4.10 7.3
kernels 7.2.30 7.4.2 > "$tmp/kernels"
must_fail "a kernel list without the series"
echo 'variables: {}' > "$pins"
cp "$pins" "$tmp/before"
must_fail "a file without versions"

# The real files: the long-term series, used by the kernel and by both halves
# of ZFS, and the modules built against that kernel.
grep -qE '^  linux-version: "7\.3\.[0-9]+"$' "$root/include/kernel.yml" || fail "the kernel is not a 7.3 release"
for element in linux-lts zfs-modules zfs; do
  grep -qx -- '- include/kernel.yml' "$root/elements/custom/$element.bst" \
    || fail "custom/$element.bst does not use include/kernel.yml"
done
grep -qxF -- '- filename: custom/linux-lts.bst' "$root/elements/custom/zfs-modules.bst" \
  || fail "the ZFS modules are not built against the kernel in the image"
grep -qxF -- '- filename: custom/zfs-modules.bst' "$root/elements/custom/kernel-modules.bst" \
  || fail "the ZFS modules are not in the image"
for override in \
  'freedesktop-sdk.bst:components/linux.bst: custom/linux-lts.bst' \
  'gnome-build-meta.bst:gnomeos/initramfs/signed-modules.bst: custom/kernel-modules.bst'; do
  grep -qxF "    $override" "$root/elements/dakota.bst" || fail "elements/dakota.bst lacks: $override"
done
if grep -rnE 'zpool"?,? +"?upgrade' "$root/elements" "$root/files"; then fail "something upgrades ZFS pools"; fi

# The workflow starts the build before it turns on auto-merge.
workflow="$root/.github/workflows/update-kernel.yml"
steps=$(grep -nE 'scripts/update-kernel\.sh|gh workflow run build\.yml --ref auto/update-kernel|gh pr merge auto/update-kernel --auto' "$workflow" \
  | sed -E 's/^[0-9]+:.*(update-kernel\.sh|workflow run|pr merge).*/\1/' | paste -sd, -)
[ "$steps" = 'update-kernel.sh,workflow run,pr merge' ] || fail "update-kernel.yml runs: $steps"

echo ok
