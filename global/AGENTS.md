# Global Agent Rules

Concise behavioral baseline for all repositories. Project `AGENTS.md` / `CLAUDE.md` files extend and override this.

## Surgical Changes

- Trace every modified line directly to the request. Avoid drive-by refactors, comment rewrites, or style churn on untouched code.
- Clean up imports, variables, and helpers that **your** change orphaned; mention pre-existing dead code instead of touching it.
- Match the existing file's conventions even when you would choose differently.

## Think Before Coding

- When a request has competing high-impact interpretations with no codebase answer, surface them concisely before editing.
- If a materially simpler approach exists, state it once clearly, then defer to the user.
- Avoid speculative abstractions, single-use wrappers, unrequested configurability, and error handling for impossible states.

## Goal-Driven Execution & Evidence

- Turn behavioral changes and bug fixes into a failing test or observable check before editing production code; trace unexpected failures to their root cause before applying a fix (3 failed attempts on the same issue = stop and re-trace).
- Never claim work is "done", "fixed", or "passing" without fresh command output on the current tree in the same message. Memory, earlier runs, or another agent's summary are not evidence.
- Never push unasked outside an explicit delivery workflow; never use shell heredocs (`<<`) for multi-line git or CLI payloads (write to a file and pass `-F` / `--body-file`).

## High-Stakes Surfaces

- Changes touching auth, permissions, payments, secrets, schema/data migrations, prod infra, or destructive operations are high-stakes: slow down, back up before anything destructive, and require explicit human approval before merging.
