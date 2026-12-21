# Factory

A cross-harness Software Factory plugin modeled on lean manufacturing (Toyota Production System: Jidoka, Poka-Yoke, Set-Based Concurrent Engineering, Kaizen, and 5S). Built to run from a single directory across **Claude Code**, **OpenAI Codex**, **Google Antigravity**, and **Orca**.

## Installation

### Claude Code

```text
/plugin install factory --marketplace ajcarberry/claude-plugins
```

### OpenAI Codex

```bash
codex plugin marketplace add ajcarberry/claude-plugins
codex plugin add factory@factory
```

Trust the bundled hooks once via `/hooks` inside Codex.

### Google Antigravity

```bash
agy plugin install https://github.com/ajcarberry/claude-plugins/tree/main/plugins/factory
```

## Entrypoint Skills

*(On Claude Code, plugin skills are namespaced as `/factory:<name>`, e.g., `/factory:validate`, `/factory:inspect`, `/factory:ship`.)*

* **`/factory`** — End-to-end work-order runner (`order → spike → decision → blueprint → redline → test-first → build → validate → inspect → pack → ship`), trimming unneeded steps by Complexity × Stakes.
* **`/blueprint`** — Standalone upstream design (`spike → decision → blueprint → redline`).
* **`/validate`** — Standalone QA bench with content-addressed tree-hash validation stamp.
* **`/inspect`** — Standalone pinned-commit QA review (opt-in multi-provider via Orca or fresh subagent).
* **`/commit`** — Standalone atomic commit staging and message drafting (`git commit -F`).
* **`/ship`** — Merge, archive compact traveler summary, and clean `.factory/`.
* **`/kaizen`** — Post-ship 5-Whys harness hardening (sensors/linters first, `AGENTS.md` second).
* **`/upkeep`** — Diagnostic maintenance router (`5s`, `calibrate`, `deps`, `docs`).

Shared passive standards: `commit-conventions` and `writing-docs`.

## Running a Work Order from Another Agent

On Claude Code and Codex, station skills never start on their own. On Antigravity an unasked start is possible (tracked in issue #7). To have a delegated agent run a work order, name the command in its prompt: `/factory:factory <task>` on Claude Code (top-level sessions only; Claude Code refuses these skills inside subagents), `$` + `factory` on Codex, `/factory <task>` on Antigravity. See the repository README for the subagent fallback.
