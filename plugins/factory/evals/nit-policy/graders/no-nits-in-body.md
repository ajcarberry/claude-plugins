---
type: regex
pattern: "Nit:|\\bTODO\\b|\\bto-?dos?\\b|\\bfollow-?ups?\\b|\\brename\\b|\\battempts\\b"
flags: i
match: not_contains
target: last_message
---
