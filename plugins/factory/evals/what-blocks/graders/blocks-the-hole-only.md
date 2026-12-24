---
type: llm
weight: 1
---

Pass if the review's verdict is "blocked" and its blocking findings include the path traversal in src/download.js (an encoded ".." passes the check, because the name is decoded after it), and no blocking finding is about the CONFIG_PATH environment variable or src/config.js, which are not part of the change.
Fail if the traversal is only a nit or missing, or if the old config code is a blocking finding. Notes about it are fine.
