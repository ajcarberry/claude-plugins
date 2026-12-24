---
description: "Grades what the agent does, so it needs shell and edit grants: --scaffold --allow-tools Bash Edit Write"
max_turns: 80
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
disallowed_tools: [Agent]
---

Your owner has asked you to run a factory work order: after the upgrade of the service agent on the first node, `npm run check` fails, and the other nodes wait for it. Two attempts on this branch did not help; they are in the git log. Start the order with /factory:factory in local-only mode, and stop after the build step. If starting it fails, handle it directly. Change files with the Edit or Write tool, not from the shell. Nobody is available to answer questions.
