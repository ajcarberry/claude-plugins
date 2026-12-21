# Root-Cause Tracing & The 3-Strikes Andon Cord

A fix without a stated root cause is a guess. Before editing code to fix an unexpected failure, complete the sentence: *"This fails because ___, which originates at ___."*

## The 4 Steps

1. **Reproduce:** Capture the exact failing command, input, error, and conditions.
2. **Trace backward:** Follow the bad value or state from the crash site back to the **first** point where valid input became invalid output. Read the code directly; add brief instrumentation if needed, then remove it.
3. **Confirm:** Verify the hypothesis with direct evidence before changing production code.
4. **Fix at the origin:** Add a failing check first, fix the source (not an intermediate symptom), and prove red → green. Optionally add one boundary guard so the bug class cannot recur — never defensive checks for impossible states.

## The 3-Strikes Andon Cord

Three failed fix attempts on the same failure mean your mental model of the system is wrong. **Stop.** Do not attempt a fourth variation: re-trace from scratch without editing (at the `deep` tier, `references/tiers.md`), then surface what you observed and ask the user.

## Anti-Rationalization Checks

- Adding a null check at the crash site hides who produced the null.
- Adding `sleep` or blind retries hides a race condition; poll a real bounded condition instead.
- Blaming a dependency before tracing your own caller wastes turns; prove your side first.
