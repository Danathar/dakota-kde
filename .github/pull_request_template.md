**Summary:** <!-- 2-4 plain sentences: what this change does and why. -->

---

## Checks

- [ ] Image gate: the `Image gate` job in `.github/workflows/build.yml` passes.
- [ ] Lint: the `.bst` files under `elements/custom` and `elements/oci` pass the `lint` job in `.github/workflows/pull-request.yml`.
- [ ] Build estimate: the estimate comment on this PR has been read, including any Dakota elements it says will build again.
- [ ] Desktop examples: `scripts/check-examples.sh` passes, and the shell scripts under `scripts/` and `tests/` pass shellcheck.
- [ ] Workflows: if `.github/workflows/` changed, the `actions-security` job (zizmor) passes.
