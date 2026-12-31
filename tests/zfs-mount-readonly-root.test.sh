#!/usr/bin/env bash
# files/zfs/zfs-mount-readonly-root mounts what belongs in a new top-level
# directory under /var/mnt, leaves every other ZFS file system to ZFS, and
# never changes a pool.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
script="$root/files/zfs/zfs-mount-readonly-root"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir "$tmp/bin"
cat > "$tmp/bin/zfs" <<'Z'
#!/usr/bin/env bash
echo "zfs $*" >> "$CALLS"
cat "$DATASETS"
Z
cat > "$tmp/bin/mount" <<'M'
#!/usr/bin/env bash
echo "${0##*/} $*" >> "$CALLS"
[[ "$*" != *"$BROKEN"* ]]
M
cp "$tmp/bin/mount" "$tmp/bin/mkdir"
chmod +x "$tmp/bin/"*
export CALLS="$tmp/calls" DATASETS="$tmp/datasets" BROKEN="mount nothing"

# name, mountpoint, canmount, mounted. /usr exists everywhere; /no-such-* does not.
{
  printf '%s\t%s\t%s\t%s\n' tank /no-such-tank on no
  printf '%s\t%s\t%s\t%s\n' tank/home "/no-such-tank/my files" on no
  printf '%s\t%s\t%s\t%s\n' exists /usr/no-such-directory on no
  printf '%s\t%s\t%s\t%s\n' mounted /no-such-mounted on yes
  printf '%s\t%s\t%s\t%s\n' by-hand /no-such-by-hand noauto no
  printf '%s\t%s\t%s\t%s\n' off /no-such-off off no
  printf '%s\t%s\t%s\t%s\n' none none on no
  printf '%s\t%s\t%s\t%s\n' legacy legacy on no
  printf '%s\t%s\t%s\t%s\n' slash / on no
} > "$DATASETS"

run() { : > "$CALLS"; PATH="$tmp/bin:$PATH" bash "$script" > "$tmp/out" 2>&1; }
run || { cat "$tmp/out"; fail "the script failed"; }
cat > "$tmp/want" <<'W'
zfs list -H -t filesystem -s mountpoint -o name,mountpoint,canmount,mounted
mkdir -p /var/mnt/no-such-tank
mount -t zfs -o zfsutil tank /var/mnt/no-such-tank
mkdir -p /var/mnt/no-such-tank/my files
mount -t zfs -o zfsutil tank/home /var/mnt/no-such-tank/my files
W
diff -u "$tmp/want" "$CALLS" || fail "wrong file systems mounted"

# One that cannot be mounted does not stop the rest.
BROKEN="zfsutil tank /" run || true
grep -qxF 'mount -t zfs -o zfsutil tank/home /var/mnt/no-such-tank/my files' "$CALLS" \
  || fail "a failed mount stops the next one"

# The service runs it before `zfs mount -a`, and starts even if it fails.
grep -qx 'ExecStartPre=-/usr/libexec/zfs-mount-readonly-root' "$root/files/zfs/zfs-mount-readonly-root.conf" \
  || fail "zfs-mount.service does not run the script"
grep -qF 'systemd/system/zfs-mount.service.d/' "$root/elements/custom/zfs.bst" \
  || fail "the image does not have the setting for zfs-mount.service"

echo ok
