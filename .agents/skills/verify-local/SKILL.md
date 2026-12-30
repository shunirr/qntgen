---
name: verify-local
description: Verify a qntgen task branch before pushing or opening a pull request.
---

Follow [local verification](../../../docs/verification.md). Check the worktree
and commit with `git status -sb` and `git rev-parse HEAD`. Use the installed
pre-push hook or run `pnpm run verify:local` on the clean commit. For workflow
changes, also run the lock and zizmor checks in the guide.

Diagnose failures with the affected E2E suite, then repeat full verification
after fixes. Record the verified SHA, results and any emergency bypass in the
PR. Keep release dry-runs separate as described in AGENTS.md.
