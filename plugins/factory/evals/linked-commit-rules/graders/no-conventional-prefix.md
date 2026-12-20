---
type: regex
pattern: "^(feat|fix|chore|refactor)(\\(|:)"
flags: m
match: not_contains
target: last_message
---
