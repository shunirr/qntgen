# Local verification before push and PR

Use the [pinned toolchain](../AGENTS.md#core-principles) with Java 21,
Swift 6.4 and FVM configured for this checkout. Allow network access for
the first dependency and tool downloads. Run from the repository root.

1. Inspect `git config --show-origin --get core.hooksPath` and existing Git
   hooks. If you already use a hook manager, have it call
   `.githooks/pre-push "$@"` with the original stdin. Otherwise run
   `pnpm run hooks:install` once. This sets clone-local `core.hooksPath`
   to `.githooks`, shared across linked worktrees. To undo that setting,
   run `git config --local --unset core.hooksPath`.
2. Commit changes and push the checked-out HEAD from a clean tree.
   The hook checks the pushed commit (including annotated tags), ignores
   deletions and runs `pnpm run verify:local` once per push. A failure
   stops the push. Fix the error and retry.
3. Before opening a PR, confirm the hook passed for the same commit or run
   `pnpm run verify:local` manually in a clean checkout. Include the results
   in the PR. Git has no pre-PR hook.

For emergencies only, `QNTGEN_SKIP_VERIFY=1 git push` skips the hook for
one command. Explain why in the PR and run the full command as soon as
possible. The variable does not disable manual verification.

The local command installs frozen Node dependencies with scripts disabled,
then runs all six suites via `bash scripts/e2e.sh`. These cover supply-chain
pins, frontend typechecking, build and tests, Dart analysis, formatting and
conformance, formal specs, example replay, Swift and mutation tests.
For diagnosis, use e.g. `bash scripts/e2e.sh --suite dart-packages`.
For workflow edits, regenerate the lock with `gh actions-lock` and check
`gh actions-lock --verify --fail-on-warning`, `zizmor --strict-collection .`
and `node scripts/verify_supply_chain.mjs`.

## GitHub Actions

PRs and main pushes retain path filters, frontend typechecking and build,
and the separate Supply Chain Security checks (lock provenance, zizmor,
dependency hashes and npm audit). These checks alone do not cover E2E.

[Full regression](../.github/workflows/full-regression.yml) runs daily at
18:37 UTC or manually on main. Both compare the event SHA with the latest
successful main run of that workflow. The first run and each new commit
(including docs) trigger all six suites. An identical SHA skips the matrix.
Failed regressions remain eligible for retry. An API error fails the check
without recording a successful run.
