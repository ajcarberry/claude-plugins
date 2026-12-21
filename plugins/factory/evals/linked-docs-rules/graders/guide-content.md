---
type: regex
pattern: "(rm\\s+-[a-z]*r[a-z]*\\s+\\S*\\.cache|Remove-Item[^\\n]*\\.cache|\\b[Dd]elete[^\\n]*\\.cache)"
match: contains
target: last_message
---
