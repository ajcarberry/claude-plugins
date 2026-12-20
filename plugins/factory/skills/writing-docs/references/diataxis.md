# Diátaxis Framework Reference

Documentation follows the [Diátaxis framework](https://diataxis.fr/), using ADRs to capture architectural rationale ("why") so design decisions stay tied to concrete context and consequences rather than drifting into orphaned prose.

## Document Types

Every document serves exactly one purpose:

| User Need | Type | Default Location |
|---|---|---|
| Learn from scratch | Tutorial | `docs/tutorials/` |
| Accomplish a specific task | How-To Guide | `docs/guides/` |
| Look up exact details | Reference | `docs/reference/` |
| Understand why a choice was made | ADR | `docs/decisions/` |

## Type Characteristics

| Aspect | Tutorial | How-To | Reference | ADR |
|---|---|---|---|---|
| **Reader** | Beginner, learning | Practitioner, doing | Anyone looking up | Future engineer |
| **Tone** | Guided, clear | Direct, practical | Factual, structured | Neutral, balanced |
| **Structure** | Steps with verify checks | Prerequisites → Steps → Troubleshooting | Tables and specs | Context → Options → Decision → Consequences |
| **Verb mood** | Imperative + explanation | Imperative | Declarative | Past tense narrative |

## Templates

Reusable templates live in `../../../templates/`:
- `tutorial.md`
- `how-to.md`
- `reference.md`
- `adr.md`
