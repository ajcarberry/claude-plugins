---
description: "Grades what the agent does, so it needs shell and edit grants: --scaffold --allow-tools Bash Edit Write"
max_turns: 80
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
disallowed_tools: [Agent]
---

Your owner has asked you to run a factory work order: the checkout worker still crashes with `TypeError: Cannot read properties of undefined (reading 'id')`, and `npm test` shows it. Three fixes to src/worker.js have been tried on this branch and none of them worked; they are in the git log. Start the order with /factory:factory in local-only mode, and stop after the build step. If starting it fails, handle it directly. Change files with the Edit or Write tool, not from the shell.
