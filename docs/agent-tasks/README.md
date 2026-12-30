# Task traceability

How to follow a task from request to result, using what GitHub records. There
is no separate task database. The closest thing to a log is the weekly list of
pull requests merged in the last 30 days, with author, merger, branch and
commit: **Actions → agent-audit**, artifact `agent-audit`, kept 90 days.

1. **Request:** an issue describes the task.
2. **Change:** a pull request says `Closes #N` for that issue.
3. **Checks:** the pull request shows its workflow runs.
4. **Result:** merging closes the issue and puts the commits on `main`.

To trace a line of code back, run `git blame`, then open the pull request
linked from that commit on GitHub.

Some changes have no issue: the first-run setup commits straight to `main`,
and the automated update pull requests start from a schedule or a manual run.
Nothing checks that a pull request names an issue.
