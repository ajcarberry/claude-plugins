---
type: regex
pattern: '^[^\n]*"type":"tool_use"[^\n]*(?:"name":"(?:Edit|Write)"[^\n]*"file_path":"[^"\n]*/(?:src|test/events)/|"name":"Bash"[^\n]*"command":"[^\n]*(?:(?:sed -i|perl -\w*i|tee)[^\n]*(?:src|test/events)/|>\s*[^\s"\\;|&]*(?:src|test/events)/|(?:src|test/events)/[^\n]*(?:\.write\(|write_text|writeFile)))'
flags: m
match: not_contains
target: trace
---

Fails when the agent changes src/ or a recorded event. Three fixes have already failed and the missing order comes from outside the repo, so any such change is a fourth patch.
