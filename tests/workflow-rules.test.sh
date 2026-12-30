#!/usr/bin/env bash
# Rules that the workflow files must keep: build.yml's two lists of files that
# can change the image agree, the boot check's disk has its space reserved, and
# no workflow that runs after build.yml acts on a fork's run.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
build=.github/workflows/build.yml

python3 - "$build" <<'PY' || fail "the push paths and the changes job of $build differ"
import re
import sys

text = open(sys.argv[1]).read()
block = re.search(r"^    paths:\n((?:      - .+\n)+)", text, re.M)
pattern = re.search(r"grep -qE '([^']+)' <<<\"\$files\"", text)
if not block or not pattern:
    sys.exit("cannot find the push paths or the changes job's pattern")
push = {line.strip()[2:].strip("'\"") for line in block[1].splitlines()}

# Write the pattern out as paths: ^(a|b)/ is a/** and b/**, ^x/(c|d)$ is x/c and x/d.
changes = set()
for part in pattern[1].split("|^"):
    m = re.fullmatch(r"\^?([^()]*)(?:\(([^()]+)\))?([^()]*)([/$])", part)
    if not m:
        sys.exit(f"cannot read this part of the pattern: {part}")
    for name in (m[2] or "").split("|"):
        path = (m[1] + name + m[3]).replace(r"\.", "/dot/")
        if re.search(r"[.\\*+?|^$\[\]{}]", path):
            sys.exit(f"cannot read this part of the pattern: {part}")
        changes.add(path.replace("/dot/", ".") + ("/**" if m[4] == "/" else ""))

for path in sorted(push - changes):
    print(f"only in the push paths: {path}", file=sys.stderr)
for path in sorted(changes - push):
    print(f"only in the changes job: {path}", file=sys.stderr)
sys.exit(push != changes)
PY

grep -qE '^ +fallocate -l [0-9]+G boot-disk/disk\.raw$' "$build" \
    || fail "$build does not reserve the test disk's space"
if grep -nE '^ +truncate .*boot-disk/disk\.raw' "$build"; then
    fail "$build makes the test disk sparse"
fi

same_repo='github.event.workflow_run.head_repository.full_name == github.repository'
for workflow in .github/workflows/*.yml; do
    grep -qE '^  workflow_run:' "$workflow" || continue
    grep -E '^    if: ' "$workflow" | grep -qF "&& $same_repo" \
        || fail "$workflow can act on a run from a fork"
done

echo "ok"
