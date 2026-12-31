#!/usr/bin/env bash
# Every ## and ### heading of README.md and the pages in docs/ has a row in
# docs/section-map.txt, which says which test reads that section (joined:) or
# why none does (prose:). This fails when the headings and the rows drift.
# A joined: row only shows that the test names the page. Whether it reads that
# section is for the person reviewing the row.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }

# Check the map of the repository in directory $1.
check() {
    python3 - "$1" <<'PY'
import pathlib
import re
import subprocess
import sys

root = pathlib.Path(sys.argv[1])
name = "docs/section-map.txt"
errors = []


def headings(path):
    """The ## and ### headings outside fenced blocks."""
    found, fence = [], ""
    for line in path.read_text(encoding="utf-8").splitlines():
        opened = re.match(r" {0,3}(`{3,}|~{3,})", line)
        if opened:
            if not fence:
                fence = opened[1]
            elif opened[1].startswith(fence):
                fence = ""
            continue
        match = not fence and re.match(r"(##|###) +(.+?)(?: +#+)? *$", line)
        if match:
            found.append(f"{match[1]} {match[2]}")
    return found


rows, page, heading = {}, None, None
for number, line in enumerate((root / name).read_text(encoding="utf-8").splitlines(), 1):
    is_heading = re.match(r"###? ", line)
    if not line.strip() or (line.startswith("#") and not is_heading):
        continue
    row = re.match(r"  (joined|prose): *(\S.*?) *$", line)
    block = re.match(r"\[(.+)\]$", line)
    if heading and not row:
        errors.append(f"{name}:{number}: {heading!r} has no joined: or prose: line")
        heading = None
    if block:
        page = block[1]
        if page in rows:
            errors.append(f"{name}:{number}: [{page}] is listed twice")
        rows.setdefault(page, {})
    elif is_heading and page:
        if line in rows[page]:
            errors.append(f"{name}:{number}: {line!r} is listed twice under [{page}]")
        heading, rows[page][line] = line, None
    elif row and heading:
        rows[page][heading], heading = (row[1], row[2]), None
    else:
        errors.append(f"{name}:{number}: cannot place this line: {line!r}")
if heading:
    errors.append(f"{name}: {heading!r} has no joined: or prose: line")

listing = subprocess.run(
    ["git", "-C", str(root), "ls-files", "-z", "--", "README.md", "docs/*.md"],
    capture_output=True, text=True, check=True,
).stdout
pages = set(filter(None, listing.split("\0")))
errors += [f"{p}: no [page] block in {name}" for p in sorted(pages - set(rows))]
errors += [f"{name}: [{p}] is not a tracked page" for p in sorted(set(rows) - pages)]

for page in sorted(pages & set(rows)):
    present = headings(root / page)
    errors += [f"{page}: {h!r} has no row in {name}" for h in present if h not in rows[page]]
    errors += [f"{name}: {page} has no heading {h!r}" for h in rows[page] if h not in present]
    # One row per heading, so two equal headings could not both be classified.
    errors += [f"{page}: {h!r} appears twice" for h in sorted(set(present)) if present.count(h) > 1]
    for h, value in rows[page].items():
        if not value or value[0] != "joined":
            continue
        test = root / value[1]
        if not (value[1].startswith("tests/") and test.is_file()):
            errors.append(f"{name}: {page} {h!r} is joined to {value[1]}, not a file under tests/")
        elif value[1] == "tests/docs-section-map.test.sh" or not any(
            pathlib.Path(page).name in code
            for code in test.read_text(encoding="utf-8").splitlines()
            if not code.lstrip().startswith("#")
        ):
            errors.append(f"{name}: {page} {h!r} is joined to {value[1]}, which does not read {page}")

for error in errors:
    print(error, file=sys.stderr)
sys.exit(bool(errors))
PY
}

check . || fail "docs/section-map.txt and the pages differ"

# The check has to fail on drift, so try it on a small repository.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fresh() {
    rm -rf "$tmp/r"
    mkdir -p "$tmp/r/docs" "$tmp/r/tests"
    git -C "$tmp/r" init -q
    # The fenced line is not a heading and needs no row.
    printf '%s\n' '# Page' '## Kept' '```sh' '## a comment' '```' >"$tmp/r/README.md"
    printf '%s\n' '[README.md]' '## Kept' '  joined: tests/reads.test.sh' >"$tmp/r/docs/section-map.txt"
    echo 'doc=README.md' >"$tmp/r/tests/reads.test.sh"
    git -C "$tmp/r" add -A
}

# The check of the fixture must fail and print $1.
drifted() {
    git -C "$tmp/r" add -A
    if check "$tmp/r" 2>"$tmp/errors"; then
        fail "passed, but should report: $1"
    fi
    grep -qF -- "$1" "$tmp/errors" || { cat "$tmp/errors" >&2; fail "did not report: $1"; }
}

fresh
check "$tmp/r" || fail "the fixture must pass before it is changed"

echo '## Added' >>"$tmp/r/README.md"
drifted "'## Added' has no row"

fresh
echo '# Page' >"$tmp/r/README.md"
drifted "has no heading '## Kept'"

fresh
echo '## New page' >"$tmp/r/docs/new.md"
drifted "docs/new.md: no [page] block"

fresh
echo '# reads README.md' >"$tmp/r/tests/reads.test.sh"
drifted "which does not read README.md"

fresh
rm "$tmp/r/tests/reads.test.sh"
drifted "not a file under tests/"

echo "ok"
