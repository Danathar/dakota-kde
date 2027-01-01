#!/usr/bin/env bash
# Install an older published image to a virtual disk, update it the way an
# installed computer does, restart it and check the result.
#
# usage: update-test.sh IMAGE:TAG OUTDIR [--follow-digest]
#
# The older image is the newest YYYYMMDD tag whose layers differ from TAG's. A
# rebuild of unchanged content gets a new digest, because the build time is in
# the image's metadata, but the same layers, and bootc refuses to update to it.
# With none there is nothing to update from, and that is a failure: a test that
# did not run must not look like a pass. scripts/boot-test.py runs
# `bootc upgrade` in the virtual machine and checks what runs after a restart.
#
# --follow-digest checks the test itself. It installs a system that follows its
# own digest instead of TAG, so it can never get an update, and passes only if
# the test fails for that reason and no other.
#
# It only reads public images. It needs sudo, podman, skopeo, jq and what
# boot-test.py needs, and 40 GB for boot-disk/disk.raw. It is meant for a
# throwaway runner (.github/workflows/update-test.yml).
set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }

usage="usage: update-test.sh IMAGE:TAG OUTDIR [--follow-digest]"
{ [ $# -eq 2 ] || { [ $# -eq 3 ] && [ "$3" = --follow-digest ]; }; } || die "$usage"
image=$1
out=$2
follow_digest=${3:-}
[[ "${image##*/}" == *:* ]] || die "the image must name a tag, got '$image'"
repository=${image%:*}
scripts="$(cd "$(dirname "$0")" && pwd)"

digest_of() { skopeo inspect --no-tags --retry-times 3 --format '{{.Digest}}' "docker://$1"; }
# The hashes of the unpacked layers, which the installed file system is made of.
# It fails when there are none, so that two unreadable lists are never equal.
layers_of() {
  skopeo inspect --config --retry-times 3 "docker://$1" | jq -ce '.rootfs.diff_ids | select(length > 0)'
}

latest=$(digest_of "$image") || die "cannot read $image"
latest_layers=$(layers_of "$repository@$latest") || die "cannot read the layers of $image"
tags=$(skopeo list-tags --retry-times 3 "docker://$repository" \
  | jq -r '.Tags[] | select(test("^[0-9]{8}$"))' | sort -r) || die "cannot list the tags of $repository"
old=
for tag in $tags; do
  digest=$(digest_of "$repository:$tag") || die "cannot read $repository:$tag"
  [ "$digest" != "$latest" ] || continue
  layers=$(layers_of "$repository@$digest") || die "cannot read the layers of $repository:$tag"
  if [ "$layers" != "$latest_layers" ]; then
    old=$digest
    break
  fi
  echo "Skipping $repository@$digest ($tag): it has the same layers as $image"
done
[ -n "$old" ] || die "no dated tag of $repository differs in content from $image, so there is nothing to update from"
echo "Installing $repository@$old ($tag), to update to $latest"

target=$image
[ -z "$follow_digest" ] || target=$repository@$old

sudo podman pull --quiet "$repository@$old"
mkdir -p boot-disk "$out"
# Reserved, not sparse, for the reason given in build.yml. Larger than there,
# because it has to hold two versions.
fallocate -l 40G boot-disk/disk.raw
# The options of build.yml (tests/update-test.test.sh compares them), and the
# image to follow. Without --target-imgref it would follow the digest.
sudo podman run --rm --privileged --pid=host --pull=never \
  -v /var/lib/containers:/var/lib/containers -v /dev:/dev \
  -v "$PWD/boot-disk:/data" --security-opt label=type:unconfined_t \
  "$repository@$old" bootc install to-disk \
  --via-loopback /data/disk.raw --filesystem btrfs --wipe \
  --composefs-backend --bootloader systemd --karg systemd.firstboot=no \
  --target-imgref "$target"
sudo chown "$(id -u):$(id -g)" boot-disk/disk.raw
sync

# The update downloads inside the virtual machine, so allow more than a boot takes.
passed=true
"$scripts/boot-test.py" boot-disk/disk.raw "$out" --timeout 1800 --update-to "$latest" \
  | tee "$out/result.log" || passed=false

if [ -n "$follow_digest" ]; then
  failed=$(grep '^boot-test: FAILED ' "$out/result.log" || true)
  [ "$passed" = false ] || die "the test passed a system that cannot update"
  [ "$failed" = 'boot-test: FAILED the running image is the update' ] \
    || die "the test failed, but not because the system did not update: ${failed:-no check failed}"
  result="As intended, the test failed a system that follows $old and cannot update"
elif [ "$passed" = false ]; then
  now=$(digest_of "$image") || now=$latest
  [ "$now" = "$latest" ] || echo "::warning::$image moved from $latest to $now during the test. Run it again."
  die "the update from $old ($tag) to $latest failed"
else
  result="Updated $old ($tag) to $latest, and the checks passed"
fi
{
  echo "$result"
  echo
  sed -n 's/^boot-test: \(boot partition .*\)/- \1/p' "$out/result.log"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
