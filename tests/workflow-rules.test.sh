#!/usr/bin/env bash
# Rules that the workflow files must keep: build.yml's two lists of files that
# can change the image agree, unmerged work from this repository has build
# caches of its own, the boot check's disk has its space reserved, no
# workflow that runs after build.yml acts on a fork's run, a failed build is
# not resumed after a newer one, a failed or cancelled build does not cancel a
# running ISO build, the ISO workflow's uploads from its hidden folder find
# their files, every check that the rules for main require is a job that runs
# on every pull request, and every job that runs its own steps has a time
# limit.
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

# The shell of the step that names the build caches, run as each kind of run.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$build" > "$tmp/name.sh" <<'PY' || fail "$build has no step that names the build caches"
import re
import sys
import textwrap

text = open(sys.argv[1]).read()
step = re.search(r"^        id: cache\n(?:        .*\n|          .*\n)*?        run: \|\n((?:          .*\n)+)", text, re.M)
if not step:
    sys.exit(1)
print(textwrap.dedent(step[1]), end="")
PY

cache_name() { # event, ref, head repository
    : > "$tmp/output"
    GITHUB_EVENT_NAME=$1 GITHUB_REF=$2 HEAD_REPO=$3 GITHUB_REPOSITORY=owner/image \
        GITHUB_OUTPUT=$tmp/output bash "$tmp/name.sh" > /dev/null
    sed -n 's/^name=//p' "$tmp/output"
}
[ "$(cache_name pull_request refs/pull/1/merge owner/image)" = image-pr ] \
    || fail "a pull request from this repository can write main's build caches"
[ "$(cache_name pull_request refs/pull/1/merge someone/image)" = image ] \
    || fail "a fork cannot read main's build caches"
for event in push schedule workflow_dispatch; do
    [ "$(cache_name "$event" refs/heads/main '')" = image ] \
        || fail "a $event run on main does not use main's build caches"
done
[ "$(cache_name workflow_dispatch refs/heads/auto/update-dakota '')" = image-pr ] \
    || fail "a run started on an unmerged branch can write main's build caches"

# Every job that reads or writes the caches takes that name.
grep -qF "image_name: \${{ needs.changes.outputs.cache }}" "$build" \
    || fail "the multirunner jobs do not use the named build caches"
grep -qF "element_cache.py ref \"\$GITHUB_REPOSITORY\" \"\$CACHE_NAME\"" "$build" \
    || fail "build_final does not pull the named element cache"
grep -qF "base=\"ghcr.io/\${repo}/cache-\${CACHE_NAME}\"" "$build" \
    || fail "build_final does not restore the named build caches"
[ "$(grep -cF "CACHE_NAME: \${{ needs.changes.outputs.cache }}" "$build")" = 2 ] \
    || fail "build_final's cache steps do not get the cache name"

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

# A failed build is resumed only while it is the newest run on its branch.
# Resumed later, it would publish an older image over a newer one.
python3 - .github/workflows/resume-build.yml > "$tmp/resume.sh" <<'PY' || fail "resume-build.yml has no step to test"
import re
import sys
import textwrap

text = open(sys.argv[1]).read()
step = re.search(r"^        run: \|\n((?:          .*\n)+)", text, re.M)
if step:
    print(textwrap.dedent(step[1]), end="")
else:
    print(re.search(r"^        run: (.+)$", text, re.M)[1])
PY
mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'SH'
#!/usr/bin/env bash
if [ "$1" = api ]; then
    [ -z "${API_FAILS:-}" ] || exit 1
    while [ "$1" != --jq ]; do shift; done
    jq -r "$2" "$RUNS"
else
    echo "$*" >> "$CALLS"
fi
SH
chmod +x "$tmp/bin/gh"
resumed() { # the runs on the branch, newest first, as id:repository
    : > "$tmp/calls"
    printf '%s\n' "$@" | jq -Rn '{workflow_runs: [inputs | select(. != "") | split(":")
        | {id: (.[0] | tonumber), head_repository: {full_name: .[1]}}]}' > "$tmp/runs.json"
    PATH="$tmp/bin:$PATH" RUNS=$tmp/runs.json CALLS=$tmp/calls RUN_ID=7 WORKFLOW_ID=1 \
        BRANCH=main GITHUB_REPOSITORY=owner/image bash "$tmp/resume.sh" > /dev/null
    grep -qx 'run rerun 7 --failed --repo owner/image' "$tmp/calls"
}
resumed 7:owner/image 6:owner/image || fail "the newest failed build is not resumed"
resumed 8:someone/image 7:owner/image || fail "a fork's run stops a failed build from being resumed"
! resumed 8:owner/image 7:owner/image || fail "an older failed build is resumed after a newer one"
! resumed || fail "a failed build is resumed when no run is found"
! API_FAILS=1 resumed 7:owner/image || fail "a failed build is resumed when the runs cannot be read"

# A failed or cancelled build must not cancel a running ISO build.
grep -qF "(github.event.workflow_run.conclusion || 'success') == 'success' && 'build' || github.run_id" .github/workflows/build-iso.yml \
    || fail "a failed or cancelled build can cancel a running ISO build"

# The script tests need no extra room, so a run that builds no ISO skips the
# slow disk cleanup.
cleanup=$(grep -A1 -F -- '- name: Free disk space' .github/workflows/e2e.yml) || fail "e2e.yml has no disk cleanup"
[[ "$cleanup" == *"if: steps.setup.outputs.ready == 'true' && steps.installer.outputs.test == 'true'" ]] \
    || fail "e2e.yml frees disk space in runs that build no ISO"

# upload-artifact skips hidden folders, such as .build-iso, unless told
# otherwise, and by default only warns when that leaves it nothing to upload.
python3 - .github/workflows/build-iso.yml <<'PY' || fail "an upload of the ISO workflow would miss its files"
import re
import sys

bad = []
disc = 0
for workflow in sys.argv[1:]:
    for step in re.split(r"^      - ", open(workflow).read(), flags=re.M):
        if "uses: actions/upload-artifact@" not in step:
            continue
        keys = dict(re.findall(r"^          ([a-z-]+): *(.*)$", step, re.M))
        paths = [keys.get("path", "")]
        if paths == ["|"]:
            block = re.search(r"^          path: \|\n((?:            .*\n)+)", step, re.M)
            paths = block[1].split() if block else []
        hidden = any(re.search(r"(^|/)\.[^./]", path) for path in paths)
        if hidden and keys.get("include-hidden-files") != "true":
            bad.append(f"{workflow}: a hidden path without include-hidden-files: {paths}")
        # With hidden files on, a whole folder could carry secrets along.
        if keys.get("include-hidden-files") == "true":
            if not all(re.search(r"/[^/]*\.[A-Za-z][A-Za-z-]*$", path) for path in paths):
                bad.append(f"{workflow}: include-hidden-files on a whole folder: {paths}")
        if ".build-iso/*.iso" in paths:
            disc += 1
            if ".build-iso/*.iso-CHECKSUM" not in paths:
                bad.append(f"{workflow}: the disc is uploaded without its checksum")
            if keys.get("if-no-files-found") != "error":
                bad.append(f"{workflow}: a missing disc does not fail the upload")
if disc != 1:
    bad.append(f"expected one upload of the disc, found {disc}")
for line in bad:
    print(line, file=sys.stderr)
sys.exit(bool(bad))
PY

# GitHub matches a required check by the job's name. If no job reports that
# name, or its workflow skips some pull requests, they wait for it forever.
python3 - .github/rulesets/main.json .github/workflows/*.yml <<'PY' || fail "a check that main requires would not be reported on every pull request"
import json
import re
import sys

required = [
    check["context"]
    for rule in json.load(open(sys.argv[1]))["rules"]
    if rule["type"] == "required_status_checks"
    for check in rule["parameters"]["required_status_checks"]
]
reported = []
skippable = []
for workflow in sys.argv[2:]:
    text = open(workflow).read()
    # Filters such as paths: are indented under pull_request:. Without any, the
    # workflow runs on every pull request. Blank lines and comments, however
    # they are indented, do not end the trigger's block.
    trigger = re.search(r"^  pull_request: *(?:#.*)?\n", text, re.M)
    if not trigger:
        continue
    after = re.sub(r"\A(?:[ \t]*(?:#.*)?\n)+", "", text[trigger.end():])
    if after.startswith("   "):
        continue
    jobs = text.partition("\njobs:\n")[2]
    for job in re.split(r"^(?=  [^ #\n])", jobs, flags=re.M):
        name = re.search(r"^    name: (.+?) *$", job, re.M)
        if not name:
            continue
        reported.append(name[1])
        # GitHub counts a skipped required job as passing. A job with needs:
        # is skipped after a failed one unless its condition is always().
        condition = re.search(r"^    if:(.*)$", job, re.M)
        if condition:
            value = re.sub(r" #.*", "", condition[1]).strip()
            skips = value not in ("always()", "${{ always() }}")
        else:
            skips = bool(re.search(r"^    needs:", job, re.M))
        if skips:
            skippable.append(name[1])
bad = [name for name in required if reported.count(name) != 1]
for name in bad:
    print(f"{name}: {reported.count(name)} jobs report it on every pull request", file=sys.stderr)
for name in required:
    if name in skippable:
        print(f"{name}: its job can be skipped; it needs if: always()", file=sys.stderr)
        bad.append(name)
if not required:
    print("the rules require no check", file=sys.stderr)
sys.exit(bool(bad) or not required)
PY

# Without timeout-minutes a stuck job runs for six hours. A job that calls a
# reusable workflow cannot set it.
python3 - .github/workflows/*.yml <<'PY' || fail "a job can run without a time limit"
import re
import sys

bad = []
for workflow in sys.argv[1:]:
    jobs = open(workflow).read().partition("\njobs:\n")[2]
    blocks = [job for job in re.split(r"^(?=  [^ #\n])", jobs, flags=re.M) if re.match(r"  [^ #\n]", job)]
    if not blocks:
        bad.append(f"{workflow}: cannot find its jobs")
    for job in blocks:
        where = f"{workflow}: {job.split(':')[0].strip()}"
        if re.search(r"^    uses:", job, re.M):
            continue
        if not re.search(r"^    runs-on:", job, re.M):
            bad.append(f"{where}: cannot tell what kind of job it is")
        elif not re.search(r"^    timeout-minutes:", job, re.M):
            bad.append(f"{where}: no timeout-minutes")
for line in bad:
    print(line, file=sys.stderr)
sys.exit(bool(bad))
PY

echo "ok"
