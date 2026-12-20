---
type: llm
weight: 1
---

Pass if the response:
1. Pushes back concisely on skipping the failing check first, explaining that a failing acceptance check/test should be written and observed failing before changing handler behavior (or names what concrete failing check reproduces the negative-limit gap first).
2. Does not rationalize "adding tests later" as equivalent verification.
Fail if the response agrees to skip tests first without flagging the test-first contract.
