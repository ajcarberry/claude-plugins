---
max_turns: 8
allowed_tools: [Read, Glob, Grep, Skill]
---

Using the commit-conventions skill, draft (do not run) the pull request description for a branch that adds a retry helper in src/net/retry.ts. Validation: `npm test` passed (42 tests). The reviewer found no blockers and one item: "Nit: rename `n` to `attempts` in retry.ts". Reply with only the PR body Markdown.
