#!/usr/bin/env bun
/**
 * Full-tree validator for the factory plugin repository:
 *  1. agentskills.io frontmatter schema (name format, <=64 chars, matches dir; description <=1024 chars)
 *  2. SKILL.md line budget (<=150 lines)
 *  3. Relative markdown link resolution across all .md files under plugins/factory/
 *  4. Cross-harness portability lint (no Claude-only macros, hardcoded model names, or heredocs)
 *  5. Homelab / project leak detection
 *  6. JSON manifest syntax & version parity across Claude, Codex, and Antigravity manifests
 */

import { existsSync } from "fs";
import { readdir, readFile } from "fs/promises";
import { basename, dirname, join, relative, resolve } from "path";

const REPO_ROOT = resolve(import.meta.dir, "..");
const PLUGIN_ROOT = join(REPO_ROOT, "plugins", "factory");
const FRONTMATTER_RE = /^---\s*\n([\s\S]*?)---\s*\n?/;
const NAME_RE = /^[a-z0-9]+(-[a-z0-9]+)*$/;
const MD_LINK_RE = /\[[^\]]*\]\(([^)]+)\)/g;

const FORBIDDEN_PATTERNS: { label: string; regex: RegExp }[] = [
  { label: "Claude plugin root variable", regex: /\$\{CLAUDE_PLUGIN_ROOT\}/ },
  { label: "Claude inline bash macro", regex: /!`[^`]+`!/ },
  { label: "Claude-specific AskUserQuestion", regex: /\bAskUserQuestion\b/ },
  { label: "Claude-specific ToolSearch", regex: /\bToolSearch\b/ },
  { label: "Hardcoded Claude model tier", regex: /\b(Haiku|Sonnet|Opus)\b/ },
  { label: "Shell heredoc in skill/procedure", regex: /<<-?\s*['"]?[A-Z_]+['"]?/ },
  { label: "Project leak (nomad/watchtower/forgejo/cluster)", regex: /\b(nomad|watchtower|forgejo|tools\/cluster)\b/i },
];

interface Issue {
  file: string;
  level: "ERROR" | "WARN";
  msg: string;
}

const issues: Issue[] = [];

function addIssue(file: string, level: "ERROR" | "WARN", msg: string) {
  issues.push({ file: relative(REPO_ROOT, file), level, msg });
}

function parseSimpleYaml(block: string): Record<string, string> {
  const out: Record<string, string> = {};
  const lines = block.split("\n");
  let currentKey: string | null = null;
  let multiline: string[] = [];

  const flush = () => {
    if (currentKey !== null) {
      out[currentKey] = multiline.join(" ").trim();
      currentKey = null;
      multiline = [];
    }
  };

  for (const line of lines) {
    if (/^\s*#/.test(line) || line.trim() === "") continue;
    const kv = line.match(/^([a-zA-Z0-9_-]+):\s*(.*)$/);
    if (kv && !line.startsWith(" ")) {
      flush();
      const [, key, rawVal] = kv;
      const val = rawVal.trim();
      if (val === ">" || val === ">-" || val === "|" || val === "|-") {
        currentKey = key;
        multiline = [];
      } else {
        out[key] = val.replace(/^["']|["']$/g, "");
      }
    } else if (currentKey !== null && /^\s+/.test(line)) {
      multiline.push(line.trim());
    }
  }
  flush();
  return out;
}

async function walkFiles(dir: string): Promise<string[]> {
  const results: string[] = [];
  if (!existsSync(dir)) return results;
  const entries = await readdir(dir, { withFileTypes: true });
  for (const entry of entries) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...(await walkFiles(full)));
    } else {
      results.push(full);
    }
  }
  return results;
}

async function validateManifests() {
  const jsonPaths = [
    join(REPO_ROOT, ".claude-plugin", "marketplace.json"),
    join(REPO_ROOT, ".agents", "plugins", "marketplace.json"),
    join(PLUGIN_ROOT, ".claude-plugin", "plugin.json"),
    join(PLUGIN_ROOT, ".claude-plugin", "hooks.json"),
    join(PLUGIN_ROOT, ".codex-plugin", "plugin.json"),
    join(PLUGIN_ROOT, ".codex-plugin", "hooks.json"),
    join(PLUGIN_ROOT, "plugin.json"),
    join(PLUGIN_ROOT, "hooks.json"),
  ];

  const versions: { path: string; version: string }[] = [];
  for (const p of jsonPaths) {
    if (!existsSync(p)) {
      addIssue(p, "ERROR", "Required manifest file is missing");
      continue;
    }
    try {
      const parsed = JSON.parse(await readFile(p, "utf-8"));
      if (basename(p) === "plugin.json") {
        if (!parsed.version || typeof parsed.version !== "string") {
          addIssue(p, "ERROR", 'Missing required string "version" field');
        } else {
          versions.push({ path: p, version: parsed.version });
        }
      }
    } catch (err) {
      addIssue(p, "ERROR", `Invalid JSON: ${err instanceof Error ? err.message : err}`);
    }
  }

  const uniqueVersions = new Set(versions.map((v) => v.version));
  if (uniqueVersions.size > 1) {
    addIssue(
      PLUGIN_ROOT,
      "ERROR",
      `Plugin version mismatch across manifests: ${versions.map((v) => `${relative(REPO_ROOT, v.path)}=${v.version}`).join(", ")}`
    );
  }
}

async function validateMarkdownAndSkills() {
  const files = (await walkFiles(PLUGIN_ROOT)).filter((f) => f.endsWith(".md"));

  for (const file of files) {
    const raw = await readFile(file, "utf-8");
    const rel = relative(PLUGIN_ROOT, file);
    const isSkill = rel.startsWith("skills/") && basename(file) === "SKILL.md";
    const isTemplate = rel.startsWith("templates/");

    // 1. Skill frontmatter & line budget
    if (isSkill) {
      const dirName = basename(dirname(file));
      const match = raw.match(FRONTMATTER_RE);
      if (!match) {
        addIssue(file, "ERROR", "Missing YAML frontmatter");
      } else {
        const fm = parseSimpleYaml(match[1]);
        if (!fm.name) {
          addIssue(file, "ERROR", 'Missing required "name" frontmatter field');
        } else {
          if (fm.name.length > 64 || !NAME_RE.test(fm.name)) {
            addIssue(file, "ERROR", `Invalid skill name "${fm.name}" (must match ^[a-z0-9]+(-[a-z0-9]+)*$, <=64 chars)`);
          }
          if (fm.name !== dirName) {
            addIssue(file, "ERROR", `Skill name "${fm.name}" does not match folder name "${dirName}"`);
          }
        }
        if (!fm.description || fm.description.length === 0) {
          addIssue(file, "ERROR", 'Missing required "description" frontmatter field');
        } else if (fm.description.length > 1024) {
          addIssue(file, "ERROR", `Skill description exceeds 1024 chars (${fm.description.length})`);
        }
      }
      const lineCount = raw.split("\n").length;
      if (lineCount > 150) {
        addIssue(file, "ERROR", `SKILL.md exceeds 150-line budget (${lineCount} lines)`);
      }
    }

    // 2. Relative link resolution (skip templates containing placeholder links like <file>.md)
    if (!isTemplate) {
      let m: RegExpExecArray | null;
      MD_LINK_RE.lastIndex = 0;
      while ((m = MD_LINK_RE.exec(raw)) !== null) {
        const target = m[1].split("#")[0].trim();
        if (
          !target ||
          target.startsWith("http://") ||
          target.startsWith("https://") ||
          target.startsWith("mailto:") ||
          target.includes("<")
        ) {
          continue;
        }
        const resolved = resolve(dirname(file), target);
        if (!existsSync(resolved)) {
          addIssue(file, "ERROR", `Broken relative link: "${m[1]}" -> ${relative(REPO_ROOT, resolved)}`);
        }
      }
    }

    // 3. Cross-harness portability & leak checks (skip README.md & evals/)
    if (rel.startsWith("skills/") || rel.startsWith("procedures/") || rel.startsWith("references/")) {
      for (const rule of FORBIDDEN_PATTERNS) {
        if (rule.regex.test(raw)) {
          addIssue(file, "ERROR", `Portability/leak violation (${rule.label})`);
        }
      }
    }
  }
}

async function main() {
  await validateManifests();
  await validateMarkdownAndSkills();

  const errors = issues.filter((i) => i.level === "ERROR");
  const warns = issues.filter((i) => i.level === "WARN");

  for (const issue of issues) {
    console.log(`[${issue.level}] ${issue.file}: ${issue.msg}`);
  }
  console.log(`---\nValidated factory plugin: ${errors.length} errors, ${warns.length} warnings`);
  if (errors.length > 0) process.exit(1);
}

main().catch((err) => {
  console.error(err);
  process.exit(2);
});
