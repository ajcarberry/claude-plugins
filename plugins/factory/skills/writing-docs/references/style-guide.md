# Default Documentation Style Guide

Applied when a repository does not define its own `docs/STYLE.md`.

## Writing Principles

- **Active voice:** "Run the build command" rather than "The build command should be run."
- **Concise sentences:** One idea per sentence; cut filler and marketing superlatives ("blazingly fast", "seamlessly", "amazing").
- **Define technical terms:** Expand acronyms on first use or link to their reference doc.
- **Verify against code:** Every command, path, flag, and config example must match the actual codebase right now.

## Formatting

- **Headers:** Use clear, consistent heading hierarchy (title case for headings; do not skip levels).
- **Code blocks:** Always declare a language tag (`bash`, `json`, `yaml`, `ts`, `go`, etc.) and make examples runnable with descriptive placeholders (`<branch-name>`, `<api-key>`). Show expected output when helpful.
- **Lists & tables:** Numbered lists for sequential steps, bullet lists for unordered items, tables for multi-attribute reference data.
- **File naming:** Lowercase hyphenated (`getting-started.md`); ADRs use zero-padded numeric prefixes (`0001-decision-name.md`).

## Single Source of Truth

Each factual datum (ports, CLI flags, config keys, schema fields) lives in **one** authoritative reference doc; guides and tutorials link to it instead of duplicating it.

## Quick Checklist

- [ ] Every command, path, and config snippet verified against source
- [ ] Broken internal links checked
- [ ] Active voice, concise sentences, no marketing language
- [ ] Single Diátaxis purpose per file; no duplicated reference tables
