# Factory

A cross-harness **Software Factory** plugin for **Claude Code**, **OpenAI Codex**, **Google Antigravity**, and **Orca** — built from a single canonical plugin directory (`plugins/factory/`).

Modeled on lean manufacturing principles (Toyota Production System: **Jidoka** autonomation, **Poka-Yoke** deterministic gates, **Set-Based Concurrent Engineering**, **Kaizen**, and **5S**) to minimize human-in-the-loop bottlenecks without sacrificing verification discipline.

## Architecture

One self-contained plugin (`plugins/factory/`) with **8 Active entrypoint skills**, **2 Shared Passive standards**, lazy-loaded station procedures (`procedures/`), and a deterministic Poka-Yoke gate (`scripts/factory-gate.sh`) whose commands do the risky steps.

### Production Line (`/factory`)

```text
/factory <task>
  └─▶ order → spike → decision → blueprint → redline → test-first → build → validate → inspect → pack → ship
```

* **`order`** classifies **Complexity × Stakes** (`Tier 1–4`) and writes `.factory/state.json`, automatically skipping unnecessary design stations on trivial or scoped work.
* **`spike`** & **`decision`** support wide partitioned discovery and Set-Based multi-provider exploration on complex work orders.
* **`test-first`** authors failing acceptance checks *before* **`build`** writes production code.
* **`validate`** runs project overrides (`.agents/validation.md` → `.claude/validation.md`) or discovered build/test/lint/E2E checks through the gate, which reads their exit codes and, when all pass on a clean tree, writes a **content-addressed tree-hash stamp** (`clean <tree-sha> <head-sha> <branch>`).
* **`inspect`** runs pinned-commit independent QA (opt-in cross-provider via Orca or fresh-context subagent), with 3rd-provider arbitration on Tier 2–3 disputes.
* **`pack`** & **`ship`** handle push, PR creation, bounded CI self-heal, PR feedback iteration, and `auto_ship` for `low`/`standard` stakes (`stakes: high` always requires human confirmation at merge).

### What the Gate Does Not Do

* **Raw `git` and `gh` commands are not policed.** The checks live in the gate's own `push`, `pr`, and `merge` commands, which the stations use. An agent that types `git push` or `gh pr create` directly skips them, and nothing stops it. The gate notices afterwards: `status`, `next`, and session start note a push or pull request made without it, and `archive` notes a merge made without it.
* **The merge confirmation is a guard rail, not a security boundary.** A hook asks before the gate's own `merge` when a person has to approve it (Codex cannot ask, so it denies and you run the command). It is there for an agent following the procedure; a command built to get past it will.
* **One exception: inside a work order the hook denies a raw merge.** Any command whose text holds a raw `gh pr merge` or `gh api .../pulls/.../merge` is denied on Claude Code, Codex, and Antigravity, even when it is only a mention, and nobody is prompted. The message tells the agent what to do instead: run the gate's `merge`, or, where the gate cannot merge the pull request (someone else's, or a repository with no checks), give you the exact command to run yourself.
* **With no work order in the agent's directory, raw merges pass without a prompt.** The hook looks only at that directory, so an agent there can also `cd` into a repository that does have a work order and merge its pull request unasked. This is accepted, not an oversight.
* **Your own terminal is not affected.** The hooks see only the shell commands an agent runs. A command you have an agent run for you is an agent's command.
* **Branch protection is the backstop.** Protect `main` with branch rules on every repository where an unreviewed merge would hurt, and always on high-stakes ones.

### Entrypoint Skills

*(On Claude Code, plugin skills are also invocable with the plugin namespace, e.g., `/factory:validate`, `/factory:inspect`, `/factory:ship`.)*

| Skill | Mode | Purpose |
|---|---|---|
| `/factory` | Active | End-to-end work-order runner or station map (no args) |
| `/blueprint` | Active | Standalone upstream design (`spike → decision → blueprint → redline`) |
| `/validate` | Active | Standalone QA bench & tree-hash stamp |
| `/inspect` | Active | Standalone pinned-commit QA inspection |
| `/commit` | Active | Standalone atomic staging & commit (`git commit -F`) |
| `/ship` | Active | Standalone PR merge, traveler archive & `.factory/` closeout |
| `/kaizen` | Active | Post-ship 5-Whys harness hardening (sensors first, `AGENTS.md` second) |
| `/upkeep` | Active | Diagnostic maintenance router (`5s`, `calibrate`, `deps`, `docs`) |
| `commit-conventions` | Shared Passive | Atomicity, commit message & PR standard, nit policy and shell rules |
| `writing-docs` | Shared Passive | Diátaxis types, style guide & project override (`docs/STYLE.md` or linked from `AGENTS.md`) |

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

### Global Agent Rules

[`global/`](global/) versions a lean ~35-line `AGENTS.md` baseline and symlinks it across Claude Code (`~/.claude/CLAUDE.md`), Antigravity (`~/.gemini/config/AGENTS.md`), and Codex (`~/.codex/AGENTS.md`):

```bash
bash global/install.sh
```

## Configuration (`.agents/factory.json`)

Configure defaults globally at `~/.agents/factory.json` or narrow per repository at `<repo>/.agents/factory.json`:

```json
{
  "auto_ship": true,
  "auto_ship_max_stakes": "standard",
  "multi_provider": false,
  "providers": ["claude", "codex", "antigravity"],
  "allowed_repos": [],
  "nit_policy": "carry",
  "shell_rules": []
}
```

`nit_policy` (`"carry"` lists `Nit:` items in the PR body; `"fix-or-drop"` fixes or drops them) and `shell_rules` (extra rules such as "no heredocs at all") can also be stated in your own or the project's `AGENTS.md` / `CLAUDE.md`; the stricter rule wins. Skills also follow links from `AGENTS.md` / `CLAUDE.md` to find a project's documentation and commit rules.

## Running a Work Order from Another Agent

The eight station skills set `disable-model-invocation: true` (Claude Code) and `allow_implicit_invocation: false` (Codex), so on those two harnesses an agent never starts a work order on its own. To have a delegated agent run one, name the command in the prompt you give it:

* **Claude Code, top-level session** (an Orca worker, `claude -p`): put `/factory:factory <task>` anywhere in the prompt, as its own word. Claude Code then lets the agent start the skill. A prompt that only says "use the factory plugin" does not.
* **Codex:** mention the skill explicitly with `$` (pick `factory` from `/skills`).
* **Antigravity:** does not honour either flag and has no explicit-only setting, so an agent there can start a station skill without being asked. The no-self-start guard does not hold on Antigravity; this gap is tracked in issue #7. Name the skill (`/factory <task>`) to make sure it is used.
* **Claude Code subagents:** Claude Code refuses these skills inside a subagent, even when named. Run the work order in the delegating session or a top-level worker. If you explicitly want a subagent to run one, tell it to take `installPath` for `factory@factory` from `claude plugin list --json` and follow the End-to-End Execution Loop in `<installPath>/skills/factory/SKILL.md`.

## Upgrading from 3.1.0 to 4.0.0

* **The gate runs the checks.** `validate --check '<command>'` replaces `stamp-begin` and `stamp-clean`, which now refuse and name it. It stamps only when every check exits 0.
* **A blocked review needs its findings.** `record-review --verdict blocked` refuses without `--findings <file>`, a JSON array that the reviewer fills in as the brief describes.
* **A third try needs three answers.** After two failures in a row of one check, or two blocks on one point, the gate refuses to go on until `rethink` has recorded them. The agent may try again, propose a better check or ask you. It cannot drop a check or a finding itself: that takes your answer, or a replacement that the independent reviewer confirmed. The gate cannot prove that an answer is yours, so it puts it into the log, the review brief and the pull request text.

A work order in progress keeps its state and its stamp. Reviews recorded before the update do not count towards a repeated point.

## Upgrading from 2.1.0 to 3.0.0

**What changes:**

* **The gate now pushes, opens the pull request, and merges.** Use `factory-gate.sh push`, `pr`, and `merge`; the stations already do. Each checks the work order first, and a refusal ends with a `Next:` step that says what to do.
* **Raw `git push` and `gh pr create` are no longer blocked.** In 2.1.0 a hook denied them in a work order when the validation stamp was stale. Now the gate only notes them afterwards. If you relied on that block, protect the branch on GitHub.
* **Raw merges no longer prompt you, as of 3.1.0.** 3.0.0 asked before every raw `gh pr merge`. Now it is denied inside a work order, where the agent is told to use the gate's `merge`, and allowed without a prompt when there is no work order. The gate's own `merge` still asks when you have to approve it. See [What the Gate Does Not Do](#what-the-gate-does-not-do).
* **Reviews are tied to a commit.** `brief` writes the reviewer's instructions. In a work order, `record-review` needs `--head <SHA the reviewer named>`, or `--inline` for a pass you did yourself. For new orders, the gate's `push`, `pr`, and `merge` refuse without a clean review of the current commit.
* **Limits are enforced.** `advance` refuses a third CI fix cycle or flake re-run. `init` refuses to replace an existing work order.
* **For scripts that read `status --json`:** `foreign_pr` can now be `"unknown"` when the lookup fails, with the reason in `pr_lookup_error`. `--bump review_cycles` is ignored. `repin-inspect` still works for one release; use `brief --target impl`.

**If a work order is in progress:** update, start a new session, and run `/factory` to resume it. Do not run `init` again.

* It keeps its state, and it is not held to the new review check.
* If a review is already out, record it with `--head` and the commit that reviewer was given.
* If you have an open pull request, a `Note:` may say the gate did not open it. It does not block anything.

## Migrating from v1 (`launchpad`, `tpm`, `docs`, `commit`)

The previous four-plugin layout (`personal-cc-plugins`) has been consolidated into the single `factory` plugin (retiring product/OSS `tpm` commands `feedback`, `triage`, `roadmap`, and `comms`). Before enabling `factory`:

1. Disable or uninstall `launchpad`, `tpm`, `docs`, and `commit` so old `PreToolUse` hooks do not overlap with `factory`.
2. Any active `.claude/mission/` directory is migrated automatically to `.factory/` the first time `factory-gate.sh init` runs.

## License

MIT
