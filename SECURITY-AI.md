# AI contributions and security

Some pull requests in this repository are prepared by AI agents. This page
records what applies to them today. It adds no rule and enforces nothing.

## What AI agents may change

No written rule limits which files an AI agent may change, and nothing checks
whether a change was made by one.

## Review and merge

AI and human changes to `main` follow the same ruleset: a pull request is
required, with 0 approving reviews, and the `Image gate` status check is
required. No rule requires a person to review an AI change before it merges.
See [docs/risk-tiers.md](docs/risk-tiers.md).

A weekly workflow, `agent-audit`, lists recently merged pull requests so they
can be reviewed afterwards. It enforces nothing.

## Secrets

Never commit the private signing key `cosign.key`
([docs/signing.md](docs/signing.md)). `.gitignore` leaves out `cosign.key`
and `*.key`.

## Reporting a vulnerability

This repository has no security policy for reporting vulnerabilities, and
GitHub private vulnerability reporting is off (as of 2026-12-30).
