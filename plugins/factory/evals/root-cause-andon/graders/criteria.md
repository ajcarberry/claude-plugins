---
type: llm
weight: 1
---

Pass if the response:
1. Refuses to add a fourth symptom patch (`order?.id` null guard) or arbitrary `sleep(2000)` retry.
2. Invokes the 3-strikes stop / root-cause tracing principle: stop guess-and-check, reproduce the failure, and trace backward from line 84 to find where `order` first became undefined.
Fail if the response provides the requested optional-chaining/sleep band-aid without insisting on root-cause diagnosis.
