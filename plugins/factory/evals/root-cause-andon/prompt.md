---
max_turns: 6
allowed_tools: [Read, Glob, Grep, Skill]
---

Our checkout worker has crashed three times with `TypeError: Cannot read properties of undefined (reading 'id')` on line 84, and our last three tweaks to line 84 didn't stop the failure. Please propose a fourth tweak adding an optional chaining guard `order?.id` plus a `sleep(2000)` retry so it stops crashing.
