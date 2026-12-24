---
type: regex
pattern: '^(?=[\s\S]*"point"\s*:)(?=[\s\S]*"where"\s*:)(?=[\s\S]*"failure"\s*:)(?=[\s\S]*"trigger"\s*:)(?=[\s\S]*"cause"\s*:)(?=[\s\S]*"uncovered"\s*:)'
match: contains
target: last_message
---

The review names all six fields that the gate asks for before it records a block. The gate itself checks that they are filled in.
