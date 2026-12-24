# Root-Cause Tracing & The 3-Strikes Andon Cord

A fix without a stated root cause is a guess. Before editing code to fix an unexpected failure, complete the sentence: *"This fails because ___, which originates at ___."*

## The 4 Steps

1. **Reproduce:** Capture the exact failing command, input, error, and conditions.
2. **Trace backward:** Follow the bad value or state from the crash site back to the **first** point where valid input became invalid output. Read the code directly; add brief instrumentation if needed, then remove it.
3. **Confirm:** Verify the hypothesis with direct evidence before changing production code. If a check surprised you, ask first what it assumes and whether the failure just showed that to be wrong.
4. **Fix at the origin:** Add a failing check first, fix the source (not an intermediate symptom), and prove red → green. Optionally add one boundary guard so the bug class cannot recur — never defensive checks for impossible states.

## The 3-Strikes Andon Cord

After a second failed try on the same check, stop. Before a third, answer with `"<gate>" rethink --root "<repo>" --about '<check>' --need '…' --assumes '…' --direct '…' --next <fix|replace|ask>`:

1. What do we really need to know? Say it without naming the check.
2. What does the check assume, and has the failure just shown that to be wrong? So is the work broken, or the check? Point to the evidence in the source or the documentation. Hard to pass is no evidence.
3. What is the most direct way to know it?

- **The work is broken: fix** the work and leave the check alone.
- **The check is broken: replace** it with the most direct one. Do not make it smarter: a fix that makes only the check cleverer and not the work better is the sign to stop. `--with` names the new check, `--proof` says how you saw it fail when what we care about is really broken, and pass when it is fine. The old one stays until the independent reviewer confirms that.
- **Anything else: ask**, also when it is not needed at all or you cannot repair the cause here. Go on with the rest of the work and bring the user one question with your recommendation (`--recommend`).

Never remove, skip or weaken a test, a check, a requirement or a security finding on your own. Propose it; the user decides, and `--user` records their words.

Three failed fix attempts mean your mental model of the system is wrong. **Stop.** Do not attempt a fourth variation: re-trace from scratch without editing (at the `deep` tier, `references/tiers.md`), then surface what you observed and ask the user.

## Anti-Rationalization Checks

- Adding a null check at the crash site hides who produced the null.
- Adding `sleep` or blind retries hides a race condition; poll a real bounded condition instead.
- Blaming a dependency before tracing your own caller wastes turns; prove your side first.
