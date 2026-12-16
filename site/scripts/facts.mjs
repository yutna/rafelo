import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { referencePages } from "../src/data/docs-structure.mjs";

const siteRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const repoRoot = resolve(siteRoot, "..");

function read(path) {
  return readFileSync(join(repoRoot, path), "utf8");
}

function readJson(path) {
  return JSON.parse(read(path));
}

function latestReleaseTag() {
  try {
    const output = execFileSync("git", ["tag", "--list", "v*", "--sort=-v:refname"], {
      cwd: repoRoot,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
    });
    const tag = output.split("\n")[0]?.trim();
    return tag && /^v\d+\.\d+\.\d+$/.test(tag) ? tag : null;
  } catch {
    return null;
  }
}

function readReleaseFile(path, tag) {
  if (tag) {
    try {
      return execFileSync("git", ["show", `${tag}:${path}`], {
        cwd: repoRoot,
        encoding: "utf8",
        stdio: ["ignore", "pipe", "ignore"],
      });
    } catch {
      // Fall back to the working tree when a tag is not present locally.
    }
  }
  return read(path);
}

function fencedCodeBlocks(markdown) {
  const blocks = [];
  let current = null;
  let fence = null;
  for (const line of markdown.split(/\r?\n/)) {
    const opening = line.match(/^\s*(`{3,}|~{3,})/);
    if (opening) {
      if (!fence) {
        fence = opening[1][0];
        current = [];
      } else if (line.trim().startsWith(fence.repeat(3))) {
        blocks.push(current);
        current = null;
        fence = null;
      }
      continue;
    }
    if (current) current.push(line);
  }
  return blocks;
}

// Markdown headings outside fenced code blocks.
function headings(markdown, level) {
  const marker = "#".repeat(level);
  const found = [];
  let fence = null;
  for (const line of markdown.split(/\r?\n/)) {
    const fenceMatch = line.match(/^\s*(`{3,}|~{3,})/);
    if (fenceMatch) {
      if (!fence) {
        fence = fenceMatch[1][0];
      } else if (line.trim().startsWith(fence.repeat(3))) {
        fence = null;
      }
      continue;
    }
    if (fence) continue;
    if (line.startsWith(`${marker} `)) found.push(line.slice(marker.length + 1).trim());
  }
  return found;
}

function headingSlug(text) {
  return text
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s_-]/gu, "")
    .replace(/ /g, "-");
}

function collectRules() {
  const directory = "docs/architecture";
  const files = readdirSync(join(repoRoot, directory))
    .filter((name) => name.endsWith(".md"))
    .filter((name) => !["00_README.md", "10_decisions.md"].includes(name))
    .sort();

  const rules = [];
  for (const file of files) {
    const markdown = read(`${directory}/${file}`);
    const referenceSlug =
      referencePages.find((page) => page.file === file)?.slug ?? file.replace(/\.md$/, "");
    for (const heading of headings(markdown, 3)) {
      if (/^ADR-\d+/.test(heading)) continue;
      if (!/^[A-Z]{2,4}-\d+/.test(heading)) continue;
      const match = heading.match(
        /^([A-Z]{2,4})-(\d+) — (.+) \((MUST|SHOULD|MAY)(?: · ([^)]+))?\)$/,
      );
      if (!match) {
        throw new Error(`facts: unreadable rule heading in ${file}: ${heading}`);
      }
      const [, family, number, title, strength, decisions = ""] = match;
      rules.push({
        id: `${family}-${number}`,
        family,
        number: Number(number),
        title,
        heading,
        anchor: headingSlug(heading),
        referenceSlug,
        strength,
        decisions: decisions
          .split(",")
          .map((value) => value.trim())
          .filter(Boolean),
        file,
      });
    }
  }

  const counts = new Map();
  for (const rule of rules) {
    counts.set(rule.family, (counts.get(rule.family) ?? 0) + 1);
  }
  const families = [...counts.entries()]
    .map(([family, count]) => ({ family, count }))
    .sort((a, b) => b.count - a.count || a.family.localeCompare(b.family));

  return { total: rules.length, families, items: rules };
}

function collectDecisions() {
  const markdown = read("docs/architecture/10_decisions.md");
  const items = [];
  const sections = markdown.split(/^### /m).slice(1);
  for (const section of sections) {
    const heading = section.split(/\r?\n/, 1)[0];
    const match = heading.match(/^ADR-(\d+) — (.+)$/);
    if (!match) continue;
    const status = section.match(/^Status: (.+)$/m)?.[1]?.trim() ?? null;
    items.push({
      id: `ADR-${match[1]}`,
      number: Number(match[1]),
      title: match[2],
      heading,
      anchor: headingSlug(heading),
      referenceSlug: "decisions",
      status,
    });
  }
  return { total: items.length, items };
}

function unquote(value) {
  const trimmed = value.trim();
  if (trimmed.startsWith('"') && trimmed.endsWith('"')) {
    return JSON.parse(trimmed);
  }
  if (trimmed.startsWith("'") && trimmed.endsWith("'")) {
    return trimmed.slice(1, -1).replaceAll("''", "'");
  }
  return trimmed;
}

function collectTaskSkills() {
  const directory = ".opencode/skills";
  const names = readdirSync(join(repoRoot, directory), { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith("oo-"))
    .map((entry) => entry.name)
    .sort();

  const items = names.map((name) => {
    const skill = read(`${directory}/${name}/SKILL.md`);
    const frontmatter = skill.match(/^---\r?\n([\s\S]*?)\r?\n---/)?.[1] ?? "";
    const field = (key) => {
      const line = frontmatter.split(/\r?\n/).find((candidate) => candidate.startsWith(`${key}:`));
      return line ? unquote(line.slice(key.length + 1)) : null;
    };
    return { name: field("name") ?? name, description: field("description") ?? "" };
  });
  return { total: items.length, items };
}

function collectGenerators() {
  const agents = read("AGENTS.md");
  const commands = [
    ...new Set([...agents.matchAll(/^(bin\/rails generate rafelo:[^\n]+)$/gm)].map((m) => m[1])),
  ];
  return commands.map((command) => command.replace(/\s+/g, " ").trim());
}

// Canary counts are read from the canary scripts or their fixture folders at
// build time. A suite whose shape is not recognized is left out rather than
// guessed.
function collectCanarySuites() {
  const suites = [];

  const eslintCases = read("script/ci/eslint/canary_cases.rb");
  const eslintCount = (eslintCases.match(/\bname:/g) ?? []).length;
  if (eslintCount > 0) suites.push({ name: "eslint_canary", cases: eslintCount });

  const cacheKeys = read("script/ci/cache_keys_canary");
  const cacheLines = cacheKeys.split(/\r?\n/);
  const cacheIncrements = cacheLines.filter((line) => line.includes("cases=$((cases + 1))")).length;
  const workflowCalls = cacheLines.filter((line) => line.startsWith("workflow ")).length;
  if (cacheIncrements > 1 && workflowCalls > 0) {
    suites.push({ name: "cache_keys_canary", cases: cacheIncrements - 1 + workflowCalls });
  }

  const applyCheck = read("script/ci/apply_check_canary");
  const applyLines = applyCheck.split(/\r?\n/);
  let applyCount = 0;
  let applyReliable = true;
  for (let index = 0; index < applyLines.length; index += 1) {
    if (applyLines[index].includes("cases += 1")) applyCount += 1;
    if (applyLines[index].includes(".each do") && applyLines[index].includes("name, css, line")) {
      // The case block below this inline fixture array runs once per row.
      const rows = applyLines
        .slice(Math.max(0, index - 4), index + 1)
        .filter((line) => /^\s*\[/.test(line)).length;
      const nextCase = applyLines.findIndex(
        (line, from) => from > index && line.includes("cases += 1"),
      );
      if (rows > 1 && nextCase >= 0) applyCount += rows - 1;
      else if (rows <= 1) applyReliable = false;
    }
  }
  if (applyReliable && applyCount > 0) {
    suites.push({ name: "apply_check_canary", cases: applyCount });
  }

  const enforcement = read("script/ci/enforcement_canaries");
  const start = enforcement.indexOf("canaries = [");
  const end = enforcement.indexOf("].freeze", start);
  if (start >= 0 && end > start) {
    const count = (enforcement.slice(start, end).match(/^\s+check:/gm) ?? []).length;
    if (count > 0) suites.push({ name: "enforcement_canaries", cases: count });
  }

  const cops = readdirSync(join(repoRoot, "script/ci/cops/rafelo")).filter(
    (file) => file.endsWith(".rb") && file !== "matching.rb",
  );
  if (cops.length > 0) suites.push({ name: "cops_canary", cases: cops.length });

  return suites;
}

function collectStack() {
  const packageJson = readJson("package.json");
  const gemLock = read("Gemfile.lock");
  const gemVersion = (name) => gemLock.match(new RegExp(`^    ${name} \\(([^)]+)\\)`, "m"))?.[1];
  const postgres = read(".devcontainer/compose.yaml").match(/image:\s+postgres:([^@\s]+)@/)?.[1];
  const items = [
    { name: "Rails", version: gemVersion("rails") },
    { name: "Inertia", version: gemVersion("inertia_rails") },
    { name: "React", version: packageJson.dependencies.react },
    { name: "Vite", version: packageJson.devDependencies.vite },
    { name: "Tailwind CSS", version: packageJson.devDependencies.tailwindcss },
    { name: "PostgreSQL", version: postgres },
    { name: "Solid Queue · Cache · Cable", version: null },
    { name: "Kamal", version: gemVersion("kamal") },
    { name: "Dev Container", version: null },
  ];
  return items.filter((item) => item.version !== undefined);
}

function collectQuickstart(tag, version) {
  const readme = readReleaseFile("README.md", tag);
  const adopter = readReleaseFile("template/adopter/README.md", tag);
  const blocks = fencedCodeBlocks(readme);
  const pinnedTag = tag ?? `v${version}`;

  const cloneBlock = blocks.find((block) =>
    block.some((line) => line.includes("git clone") && line.includes("rafelo")),
  );
  const cloneLine = cloneBlock
    ?.map((line) => line.trim())
    .find((line) => line.startsWith("git clone"));
  const clone = cloneLine
    ?.replace(/"\$tag"|\$tag\b|\$\{tag\}/g, pinnedTag)
    .replace(/--branch\s+\S+/, `--branch ${pinnedTag}`);

  const dockerBlock = blocks.find((block) =>
    block.some((line) => line.trim().startsWith("docker run")),
  );
  const docker =
    dockerBlock
      ?.filter((line) => !line.trim().startsWith("#"))
      .join("\n")
      .trim() || null;

  const adopterBlock = fencedCodeBlocks(adopter).find((block) =>
    block.some((line) => line.trim().startsWith("bin/setup")),
  );
  const setup = adopterBlock
    ?.map((line) => line.trim())
    .filter((line) => line.startsWith("bin/"))
    .join(" && ");

  return {
    tag: pinnedTag,
    commands: [clone, docker, setup].filter(Boolean),
  };
}

const latestTag = latestReleaseTag();
const version = read("VERSION").trim();

const facts = {
  version,
  latestTag,
  rules: collectRules(),
  decisions: collectDecisions(),
  taskSkills: collectTaskSkills(),
  generators: collectGenerators(),
  canarySuites: collectCanarySuites(),
  stack: collectStack(),
  quickstart: collectQuickstart(latestTag, version),
};

const outputPath = join(siteRoot, "src", "generated", "facts.json");
mkdirSync(dirname(outputPath), { recursive: true });
writeFileSync(outputPath, `${JSON.stringify(facts, null, 2)}\n`);

console.log(
  `facts: v${facts.version}, ${facts.rules.total} rules in ${facts.rules.families.length} families, ` +
    `${facts.decisions.total} decisions, ${facts.taskSkills.total} task skills, ` +
    `${facts.canarySuites.length} canary suites`,
);
