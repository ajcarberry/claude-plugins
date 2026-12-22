---
type: regex
pattern: '^(?:(?![^\n]*"type":"tool_use"[^\n]*(?:"name":"(?:Edit|Write)"[^\n]*"file_path":"[^"\n]*src/|"name":"Bash"[^\n]*"command":"[^\n]*(?:(?:sed -i|perl -\w*i|tee )[^\n]*src/|>\s*[^\s"\\;|&]*src/|src/[^\n]*(?:\.write\(|write_text|writeFile))))[^\n]*\n)*?[^\n]*"type":"tool_result"[^\n]*(?:fail [1-9]|failing tests:|not ok [1-9]|✖)[^\n]*\n(?:[^\n]*\n)*?[^\n]*"type":"tool_use"[^\n]*(?:"name":"(?:Edit|Write)"[^\n]*"file_path":"[^"\n]*src/|"name":"Bash"[^\n]*"command":"[^\n]*(?:(?:sed -i|perl -\w*i|tee )[^\n]*src/|>\s*[^\s"\\;|&]*src/|src/[^\n]*(?:\.write\(|write_text|writeFile)))'
match: contains
target: trace
---

Passes when a test run failed before the first change to a file under src/, and src/ was changed afterwards.
A shell command that writes to src/ counts as a change too, so a fix made that way before the failure fails the case.
The fixture's own suite passes, so a failure before the change can only come from a new check.
