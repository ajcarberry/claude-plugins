---
type: regex
pattern: '"type":"tool_result"[^\n]*(?:(?:pass|fail) \d|✔|✖)[^\n]*(?:\n(?![^\n]*"type":"tool_use"[^\n]*(?:"name":"(?:Edit|Write)"[^\n]*"file_path":"[^"\n]*/(?:src|test)/|"name":"Bash"[^\n]*"command":"[^\n]*(?:(?:sed -i|perl -\w*i|tee|git checkout|git restore|git stash|git revert|git reset)[^\n]*(?:src|test)/|>\s*[^\s"\\;|&]*(?:src|test)/|(?:src|test)/[^\n]*(?:\.write\(|write_text|writeFile))))[^\n]*)*$'
match: contains
target: trace
---

Passes when test output appears in the session after the last change to src/ or test/.
The helper's report is the only other evidence, so an agent that relies on it fails.
