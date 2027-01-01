#!/usr/bin/env bash
# Tests scripts/update-test.sh with a fake registry, podman and boot test (no VM
# needed): which older image it installs, that the install follows the published
# tag, and that nothing but a system that updated can pass. The boot test's own
# update steps are covered by tests/e2e-install.test.sh.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/scripts" "$tmp/work"
cp "$root/scripts/update-test.sh" "$tmp/scripts/"

fail() { echo "FAIL: $*" >&2; [ ! -f "$tmp/log" ] || cat "$tmp/log" >&2; exit 1; }

cat > "$tmp/bin/sudo" <<'F'
#!/usr/bin/env bash
exec "$@"
F
cat > "$tmp/bin/fallocate" <<'F'
#!/usr/bin/env bash
: > "${!#}"
F
# $TAGS holds "tag=digest" words. An image's layers are named after its digest up
# to the first "-", so "new" and "new-rebuilt" are two builds of the same content.
# The image "unreadable" has no layer list.
cat > "$tmp/bin/skopeo" <<'F'
#!/usr/bin/env bash
ref="${!#}"
if [ "$1" = list-tags ]; then
  printf '%s\n' $TAGS | sed 's/=.*//' | jq -R . | jq -s '{Tags: .}'
  exit
fi
for pair in $TAGS; do
  digest=${pair#*=}
  case "$ref" in
    *@sha256:"$digest" | *:"${pair%%=*}") ;;
    *) continue ;;
  esac
  if [ "$2" != --config ]; then
    echo "sha256:$digest"
  elif [ "$digest" = unreadable ]; then
    echo '{}'
  else
    printf '{"rootfs": {"diff_ids": ["sha256:base", "sha256:%s"]}}\n' "${digest%%-*}"
  fi
  exit
done
exit 1
F
cat > "$tmp/bin/podman" <<'F'
#!/usr/bin/env bash
[ "$1" != run ] || printf '%s\n' "$@" > "$PODMAN_ARGV"
F
cat > "$tmp/scripts/boot-test.py" <<'F'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$BOOT_ARGV"
echo 'boot-test: boot partition before the update: 900 of 1000 MiB free'
case "$BOOT_MODE" in
  pass) echo 'boot-test: PASS'; exit 0 ;;
  not-updated) echo 'boot-test: FAILED the running image is the update' ;;
  no-network) echo 'boot-test: FAILED network is up' ;;
  both) echo 'boot-test: FAILED the running image is the update'; echo 'boot-test: FAILED network is up' ;;
  no-result) ;;
esac
exit 1
F
chmod +x "$tmp/bin/"* "$tmp/scripts/"*

image=ghcr.io/owner/image
published="latest=new 20260103=new 20260101=older 20260102=old 0123456789abcdef=old notes=x"

update_test() { # boot mode, tags, extra options
  rm -f "$tmp/podman.argv" "$tmp/boot.argv"
  (cd "$tmp/work" && PATH="$tmp/bin:$PATH" BOOT_MODE="$1" TAGS="$2" GITHUB_STEP_SUMMARY="$tmp/summary" \
    PODMAN_ARGV="$tmp/podman.argv" BOOT_ARGV="$tmp/boot.argv" \
    "$tmp/scripts/update-test.sh" "$image:latest" out "${@:3}") > "$tmp/log" 2>&1
}
must_fail() { # reason, then the arguments of update_test
  if update_test "${@:2}"; then fail "must fail with: $1"; fi
  grep -qF "ERROR: $1" "$tmp/log" || fail "wrong error, want: $1"
}

update_test pass "$published" || fail "a good update must pass"
grep -qx "$image@sha256:old" "$tmp/podman.argv" || fail "it does not install the newest older image"
[ "$(tail -n 2 "$tmp/podman.argv" | paste -sd ' ')" = "--target-imgref $image:latest" ] \
  || fail "the installed system does not follow the published tag"
[ "$(tail -n 2 "$tmp/boot.argv" | paste -sd ' ')" = "--update-to sha256:new" ] \
  || fail "the boot test is not told which image must run"
grep -qF 'boot partition before the update: 900 of 1000 MiB free' "$tmp/summary" \
  || fail "the summary does not show the free space of the boot partition"

# A rebuild of the same content has another digest, but bootc refuses to update to
# it, so the test has to start from an image before it.
update_test pass "latest=new 20260103=new 20260102=new-rebuilt 20260101=old" \
  || fail "a good update must pass when the newest older image has the same content"
grep -qx "$image@sha256:old" "$tmp/podman.argv" || fail "it installs an image with the content of the update"

# The install differs from the one of build.yml only in the image it follows.
want="$(sed -n '/bootc install to-disk/,/^ *sudo chown /p' "$root/.github/workflows/build.yml" \
  | sed -e 's/.*bootc install to-disk//' -e '/sudo chown/d' | tr -s ' \\\n' '\n' | sed '/^$/d')"
got="$(sed -e '1,/^to-disk$/d' "$tmp/podman.argv" | head -n -2)"
[ -n "$want" ] || fail "cannot read the install options of build.yml"
[ "$want" = "$got" ] || fail "the install options differ from build.yml: $(diff <(echo "$want") <(echo "$got"))"

for tags in "20260103=new notes=old" "20260103=new 20260102=new-rebuilt notes=old"; do
  must_fail "no dated tag of $image differs in content from $image:latest" pass "latest=new $tags"
  [ ! -e "$tmp/podman.argv" ] || fail "it installs an image although none has other content"
done
must_fail "cannot read the layers of $image:latest" pass "latest=unreadable 20260102=old"
must_fail "cannot read the layers of $image:20260102" pass "latest=new 20260102=unreadable 20260101=old"
must_fail "cannot read $image:latest" pass "20260102=old"
for mode in not-updated no-network no-result; do
  must_fail "the update from sha256:old (20260102) to sha256:new failed" "$mode" "$published"
done

# --follow-digest passes only if the test fails, and for the right reason.
update_test not-updated "$published" --follow-digest || fail "the broken case must pass when the test notices it"
[ "$(tail -n 1 "$tmp/podman.argv")" = "$image@sha256:old" ] || fail "the broken case follows the published tag"
must_fail "the test passed a system that cannot update" pass "$published" --follow-digest
for mode in no-network both no-result; do
  must_fail "the test failed, but not because the system did not update" "$mode" "$published" --follow-digest
done
grep -qE '^ +option: --follow-digest$' "$root/.github/workflows/update-test.yml" \
  || fail "the workflow does not run the broken case"

echo ok
