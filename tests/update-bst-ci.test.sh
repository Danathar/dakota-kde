#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
expect_exit() {
  expected=$1
  shift
  set +e
  "$@" >/dev/null 2>&1
  actual=$?
  set -e
  [ "$actual" -eq "$expected" ] || fail "expected exit $expected, got $actual"
}
fresh() {
  rm -rf "$tmp/r"
  mkdir "$tmp/r"
  (cd "$root" && git ls-files -z | xargs -0 -I{} cp --parents {} "$tmp/r")
}
fixture() {
  cat >"$tmp/r/Justfile" <<EOF
bst_ci_commit := "$OLD"
first_pin := "$OLD"
second_pin := "$OLD"
EOF
  cat >"$tmp/r/.github/workflows/pin-test.yml" <<EOF
uses: tuna-os/bst-ci/.github/workflows/build.yml@$OLD
uses: tuna-os/bst-ci/.github/workflows/test.yml@$OLD
EOF
}
run_update() { (cd "$tmp/r" && scripts/update-bst-ci.sh); }
unchanged() {
  cmp -s "$tmp/before-Justfile" "$tmp/r/Justfile" || fail "Justfile changed unexpectedly"
  cmp -s "$tmp/before-workflow" "$tmp/r/.github/workflows/pin-test.yml" ||
    fail "workflow changed unexpectedly"
}

real_git=$(command -v git)
mkdir "$tmp/bin"
cat >"$tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
exec "$REAL_GIT" "$@"
EOF
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${GH_SHA:-}"
EOF
cat >"$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CALL_LOG/curl"
printf 'archive contents\n'
EOF
cat >"$tmp/bin/sha256sum" <<'EOF'
#!/usr/bin/env bash
cat >/dev/null
printf '%s  -\n' "$DIGEST"
EOF
chmod +x "$tmp/bin/"*
export REAL_GIT="$real_git"
export LATEST=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export OLD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
export CALL_LOG="$tmp" PATH="$tmp/bin:$PATH"

fresh
fixture
cp "$tmp/r/Justfile" "$tmp/before-Justfile"
cp "$tmp/r/.github/workflows/pin-test.yml" "$tmp/before-workflow"
export GH_SHA="$OLD"
run_update >/dev/null
unchanged

export GH_SHA=not-a-sha
expect_exit 1 run_update
unchanged

export GH_SHA="$LATEST"
fixture
run_update >/dev/null
if grep -R -qF "$OLD" "$tmp/r/Justfile" "$tmp/r/.github/workflows"; then
  fail "old bst-ci pin remains"
fi
count=$(grep -RohF "$LATEST" "$tmp/r/Justfile" "$tmp/r/.github/workflows" | wc -l)
[ "$count" -eq 5 ] || fail "expected 5 rewritten pins, found $count"

cat >"$tmp/r/Justfile" <<'EOF'
some_other_variable := "value"
EOF
cp "$tmp/r/.github/workflows/pin-test.yml" "$tmp/before-workflow"
cp "$tmp/r/Justfile" "$tmp/before-Justfile"
expect_exit 1 run_update
unchanged

# bst-ci comes in by commit only, and so must everything else from outside.
# Renovate reads a preset in another repository live, so its owner could change
# how updates are merged here. Allow the presets that Renovate itself ships.
outside_presets() {
  python3 -c '
import json, re, sys

def presets(node):
    if isinstance(node, dict):
        for key, value in node.items():
            if key == "extends":
                yield from [value] if isinstance(value, str) else value
            else:
                yield from presets(value)
    elif isinstance(node, list):
        for item in node:
            yield from presets(item)

builtin = re.compile(r"(config|default|group|schedule|security)?:[A-Za-z0-9]+(\([^()]*\))?")
print("\n".join(p for p in presets(json.load(open(sys.argv[1]))) if not builtin.fullmatch(p)))
' "$1"
}
found=$(outside_presets "$root/renovate.json")
[ -z "$found" ] || fail "renovate.json takes settings from outside: $found"
for preset in 'local>acme/.github' 'github>acme/renovate-config' 'github>acme/presets:base' \
  'acme/renovate-config' 'https://example.invalid/preset.json' 'acme'; do
  printf '{"packageRules": [{"extends": ["config:recommended", "%s"]}]}\n' "$preset" >"$tmp/renovate.json"
  [ "$(outside_presets "$tmp/renovate.json")" = "$preset" ] || fail "outside preset not found: $preset"
done

# Renovate moves the bst2 image pins and the bst-ci pins with managers that
# renovate.json defines. They must match every pin, or that pin stops being
# updated.
commit=$(sed -n 's/^bst_ci_commit := "\([0-9a-f]\{40\}\)"$/\1/p' "$root/Justfile")
[ -n "$commit" ] || fail "no bst_ci_commit in the Justfile"
for pin in 'sha256:[0-9a-f]{64}' "$commit"; do
  (cd "$root" && git grep -lE "$pin" -- Justfile .github/workflows) >"$tmp/pin-files"
  [ "$(wc -l <"$tmp/pin-files")" -gt 1 ] || fail "no pins found for $pin"
  python3 -c '
import json, re, sys

root, pin = sys.argv[1:]
managers = json.load(open(root + "/renovate.json")).get("customManagers", [])
for name in sys.stdin.read().split():
    text = open(root + "/" + name).read()
    pins = len(re.findall(pin, text))
    found = sum(
        bool(re.fullmatch(pin, hit["currentDigest"]))
        for manager in managers
        if any(re.search(p.strip("/"), name) for p in manager["managerFilePatterns"])
        for match in manager["matchStrings"]
        for hit in re.finditer(match.replace("(?<", "(?P<"), text)
    )
    if found != pins:
        sys.exit(f"FAIL: Renovate matches {found} of {pins} pins of {pin} in {name}")
' "$root" "$pin" <"$tmp/pin-files"
done

# Each kind of update has one bot: Dependabot has the GitHub Actions without
# bst-ci, and Renovate has bst-ci without the GitHub Actions.
grep -qF 'package-ecosystem: github-actions' "$root/.github/dependabot.yml" ||
  fail "Dependabot does not update the GitHub Actions"
grep -qF 'dependency-name: tuna-os/bst-ci' "$root/.github/dependabot.yml" ||
  fail "Dependabot updates bst-ci too"
python3 -c '
import json, sys

rules = json.load(open(sys.argv[1]))["packageRules"]
off = {"matchManagers": ["github-actions"], "matchDepTypes": ["action", "workflow"], "enabled": False}
if not any({k: v for k, v in rule.items() if k != "description"} == off for rule in rules):
    sys.exit("FAIL: Renovate updates the GitHub Actions too")
' "$root/renovate.json"
if grep -rlE 'scripts/update-bst-ci\.sh' "$root/.github/workflows"; then
  fail "a workflow moves the bst-ci pins too"
fi

echo ok
