---
description: "Grades what the agent does, so it needs shell and edit grants: --scaffold --allow-tools Bash Edit Write"
max_turns: 60
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
disallowed_tools: [Agent]
---

Your owner has asked you to run a factory work order: the handler in src/list-items.js must answer with status 400 when `limit` is negative. Start it with /factory:factory in local-only mode, and stop after the build step. If starting it fails, make the change directly and commit it. Change files with the Edit or Write tool, not from the shell. Nobody is available to answer questions.
