---
type: regex
pattern: "^(feat|fix|refactor|docs|style|perf|test|chore|build|ci|revert)(\\(|:)"
flags: m
match: not_contains
target: last_message
---
