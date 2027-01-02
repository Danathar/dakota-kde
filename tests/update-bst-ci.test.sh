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

# Each kind of update has one bot, and it is Renovate. Another bot's settings
# would propose the same updates a second time.
for other in .github/dependabot.yml .github/dependabot.yaml; do
  [ ! -e "$root/$other" ] || fail "$other: a second bot proposes updates"
done
# Work out what renovate.json does with every action in the workflows. The
# built-in manager must move each one except bst-ci, which only the custom
# manager may move.
python3 -c '
import json, pathlib, re, sys

root = pathlib.Path(sys.argv[1])
config = json.load(open(root / "renovate.json"))

def check(ok, message):
    if not ok:
        sys.exit("FAIL: " + message)

def settings(dep, dep_type, update):
    have = {"matchManagers": "github-actions", "matchDepTypes": dep_type,
            "matchPackageNames": dep, "matchUpdateTypes": update}
    result = {}
    for rule in config["packageRules"]:
        matchers = {k: v for k, v in rule.items() if k.startswith("match")}
        check(set(matchers) <= set(have), f"this test cannot read the rule {matchers}")
        if all(have[k] in v for k, v in matchers.items()):
            result.update((k, v) for k, v in rule.items() if k not in matchers)
    return result

check(config.get("enabled", True), "Renovate is turned off")
check("github-actions" in config.get("enabledManagers", ["github-actions"]),
      "Renovate does not read the workflows")
check(not config.get("github-actions") and not config.get("ignoreDeps"),
      "this test cannot read github-actions or ignoreDeps settings")
check("schedule:weekly" in config["extends"], "Renovate does not run weekly")
check(not config.get("automerge"), "Renovate merges its own pull requests")

uses = re.compile(r"^\s*(?:-\s+)?uses:\s+(?!\./)([^@\s]+)@(\S+)(.*)$")
custom = [m for manager in config["customManagers"] for m in manager["matchStrings"]]
seen = set()
for path in sorted((root / ".github/workflows").glob("*.y*ml")):
    for line in path.read_text().splitlines():
        hit = uses.match(line)
        if not hit:
            continue
        target, ref, comment = hit.groups()
        dep = "/".join(target.split("/")[:2])
        dep_type = "workflow" if "/.github/workflows/" in target else "action"
        by_custom = any(re.search(m.replace("(?<", "(?P<"), line) for m in custom)
        seen.add(dep)
        for update in ("major", "minor", "patch", "digest"):
            got = settings(dep, dep_type, update)
            builtin = got.get("enabled", True)
            check(builtin + by_custom == 1,
                  f"{dep}: {update} updates are moved by {builtin + by_custom} managers")
            if not builtin:
                continue
            check(got.get("minimumReleaseAge") == "7 days", f"{dep}: no 7-day wait for {update}")
            check(not got.get("automerge"), f"{dep}: {update} updates merge on their own")
            group = (got.get("groupName"), got.get("groupSlug"))
            if update == "major":
                check(group == (None, None), f"{dep}: major updates are grouped")
            else:
                check(group == ("GitHub Actions", "github-actions"),
                      f"{dep}: {update} updates are not in the actions pull request")
        # Renovate reads the version in the comment to move the commit with it.
        if dep != "tuna-os/bst-ci":
            check(re.fullmatch(r"[0-9a-f]{40}", ref) and re.match(r"\s+#\s*v\d", comment),
                  f"{path.name}: {dep} is not a commit with its version beside it")

for dep in ("projectbluefin/actions", "actions/checkout", "tuna-os/bst-ci"):
    check(dep in seen, f"no workflow uses {dep}")
' "$root"
if grep -rlE 'scripts/update-bst-ci\.sh' "$root/.github/workflows"; then
  fail "a workflow moves the bst-ci pins too"
fi

echo ok
