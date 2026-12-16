import { mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  dayOneCards,
  findGroup,
  forAiEntries,
  generatedReferencePages,
  guideGroups,
  referencePages,
} from "../src/data/docs-structure.mjs";

const scriptDir = dirname(fileURLToPath(import.meta.url));
const siteRoot = resolve(scriptDir, "..");
const repoRoot = resolve(siteRoot, "..");
const docsRoot = join(siteRoot, "src/content/docs/docs");
const referenceRoot = join(docsRoot, "reference");
const publicRoot = join(siteRoot, "public");
const facts = JSON.parse(readFileSync(join(siteRoot, "src/generated/facts.json"), "utf8"));

const BASE = "https://yutna.github.io/rafelo/";
const ruleById = new Map(facts.rules.items.map((rule) => [rule.id, rule]));

function read(path) {
  return readFileSync(join(repoRoot, path), "utf8");
}

function write(path, content) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
}

function yamlString(value) {
  return JSON.stringify(String(value));
}

function frontmatter(fields) {
  const lines = ["---"];
  for (const [key, value] of Object.entries(fields)) {
    if (value !== undefined && value !== null) {
      const serialized =
        typeof value === "boolean" || typeof value === "number" ? String(value) : yamlString(value);
      lines.push(`${key}: ${serialized}`);
    }
  }
  lines.push("---", "");
  return lines.join("\n");
}

function decodeEntities(value) {
  const entities = { "&lt;": "<", "&gt;": ">", "&amp;": "&", "&quot;": '"', "&#39;": "'" };
  return String(value).replace(/&(?:lt|gt|amp|quot|#39);/g, (entity) => entities[entity]);
}

function stripTags(value) {
  let output = "";
  let inTag = false;
  for (const character of String(value)) {
    if (character === "<") {
      inTag = true;
      continue;
    }
    if (character === ">" && inTag) {
      inTag = false;
      continue;
    }
    if (!inTag) output += character;
  }
  return output;
}

function readFrontmatter(text) {
  const match = text.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?/);
  if (!match) return { data: {}, body: text };
  const data = {};
  for (const line of match[1].split(/\r?\n/)) {
    const field = line.match(/^([A-Za-z0-9_]+):\s*(.*)$/);
    if (!field) continue;
    let value = field[2].trim();
    if (value.startsWith('"') && value.endsWith('"')) {
      try {
        value = JSON.parse(value);
      } catch {
        value = value.slice(1, -1);
      }
    } else if (value.startsWith("'") && value.endsWith("'")) {
      value = value.slice(1, -1);
    }
    data[field[1]] = value;
  }
  return { data, body: text.slice(match[0].length) };
}

// ---------- Guide sources and usage map ----------

const guideFiles = [];

for (const group of guideGroups) {
  const dir = join(docsRoot, group.id);
  for (const step of group.steps) {
    const path = join(dir, `${step.slug}.mdx`);
    try {
      readFileSync(path);
      guideFiles.push(path);
    } catch {
      {
        // The guide page is missing; leave it out of the manifest instead of guessing.
      }
    }
  }
}

const RULE_ID = /\b(?:ARCH|BE|CT|FE|GEN|OOP|OPS|SEC|TS|WF)-\d{2}\b|\bADR-\d{2}\b/g;

const usage = new Map();
for (const file of guideFiles) {
  const text = readFileSync(file, "utf8");
  const { data } = readFrontmatter(text);
  const group = findGroup(String(data.group));
  if (!group) continue;
  const step = group.steps.find(
    (candidate) =>
      candidate.slug ===
      file
        .split("/")
        .at(-1)
        .replace(/\.mdx$/, ""),
  );
  if (!step) continue;
  const stepIndex = group.steps.findIndex((candidate) => candidate.slug === step.slug) + 1;
  const label = `${group.title}${group.id === "tutorial" || group.id === "quickstart" ? ` step ${stepIndex}` : ""} · ${step.title}`;
  const target = `../../${group.id}/${step.slug}/`;
  const ids = new Set(text.match(RULE_ID) ?? []);
  for (const id of ids) {
    if (!usage.has(id)) usage.set(id, []);
    usage.get(id).push({ label, target });
  }
}

const landing = readFileSync(join(siteRoot, "src/pages/index.astro"), "utf8");
for (const id of new Set(landing.match(RULE_ID) ?? [])) {
  if (!ruleById.has(id) && !/^ADR-/.test(id)) continue;
  if (!usage.has(id)) usage.set(id, []);
  usage.get(id).push({ label: "Landing page", target: "../../../" });
}

function usedInLine(id) {
  const entries = usage.get(id) ?? [];
  const unique = [];
  const seen = new Set();
  for (const entry of entries) {
    if (seen.has(entry.target)) continue;
    seen.add(entry.target);
    unique.push(entry);
  }
  if (unique.length === 0) return "";
  const links = unique
    .slice(0, 12)
    .map((entry) => `[${entry.label}](${entry.target})`)
    .join(", ");
  return `<p class="used-in"><strong>Used in:</strong> ${links}</p>`;
}

// Insert "Used in" after rule/ADR headings, skipping fenced code.
function withUsageLinks(markdown, isDecisionFile) {
  const lines = markdown.split(/\r?\n/);
  const output = [];
  let fence = null;
  for (const line of lines) {
    const fenceMatch = line.match(/^\s*(`{3,}|~{3,})/);
    if (fenceMatch) {
      if (!fence) fence = fenceMatch[1][0];
      else if (line.trim().startsWith(fence.repeat(3))) fence = null;
      output.push(line);
      continue;
    }
    if (!fence && /^### /.test(line)) {
      let id = null;
      let match = line.match(/^### ([A-Z]{2,4}-\d+) — /);
      if (match) id = match[1];
      if (!id && isDecisionFile) {
        match = line.match(/^### (ADR-\d+) — /);
        if (match) id = match[1];
      }
      output.push(line);
      if (id) {
        const used = usedInLine(id);
        if (used) output.push("", used);
      }
      continue;
    }
    output.push(line);
  }
  return output.join("\n");
}

// ---------- Reference pages ----------

rmSync(referenceRoot, { recursive: true, force: true });
mkdirSync(referenceRoot, { recursive: true });

for (const page of referencePages) {
  const source = read(`docs/architecture/${page.file}`);
  let body = withUsageLinks(source, page.file === "10_decisions.md");
  body = body.replace(/^# .*\r?\n(?:\r?\n)?/, "");
  if (page.file === "10_decisions.md") {
    body = `## Decision records\n\n${body}`;
  }
  write(
    join(referenceRoot, `${page.slug}.md`),
    `${frontmatter({
      title: page.title,
      description: page.description,
      tableOfContents: false,
    })}${body}`,
  );
}

const rulesPageBody = `Every rule has an id, a strength and the topic file where it is defined. Use the family links to jump to the rule.

${facts.rules.families
  .map((family) => {
    const rules = facts.rules.items.filter((rule) => rule.family === family.family);
    return `## ${family.family} · ${family.count} rules

${rules
  .map(
    (rule) =>
      `- [${rule.id} — ${rule.title}](../${rule.referenceSlug}/#${rule.anchor}) (${rule.strength})`,
  )
  .join("\n")}`;
  })
  .join("\n\n")}
`;
write(
  join(referenceRoot, "rules.md"),
  `${frontmatter({
    title: "Rules by family",
    description: `${facts.rules.total} rules in ${facts.rules.families.length} families, with the page where each one is defined.`,
    tableOfContents: false,
  })}${rulesPageBody}`,
);

const glossaryTerms = [
  [
    "BFF (backend-for-frontend)",
    "Rails owns HTTP, sessions, edge authorization, page props, i18n and every upstream call; the browser talks only to Rails (ARCH-01, ARCH-02).",
  ],
  [
    "Engine",
    "A Rails engine module boundary. Every engine is one of core, design_system, a domain engine, or a product module (ARCH-04).",
  ],
  [
    "Kernel engines",
    "`engines/core` (`Rafelo::Core`, `@core/`) and `engines/design_system` (`Rafelo::DesignSystem`, `@design_system/`). Both depend on nothing in the repository (ARCH-04).",
  ],
  [
    "Product module",
    "An engine that holds one product area with routes, pages and a registry entry, for example `engines/example_orders` (ARCH-04, ARCH-06).",
  ],
  [
    "Domain engine",
    "An engine that holds a shared concept — a gateway, value objects and public components — with no routes, pages or registry entry, for example `engines/example_customers` (ARCH-04).",
  ],
  [
    "Upstream",
    "A named API configured in `config/upstreams.yml`. Upstreams own business data and business rules; Rails never mirrors them (ARCH-03, BE-08).",
  ],
  [
    "Gateway",
    "The one object per upstream resource that declares its upstream and token kind, calls the named client, and maps upstream JSON into `Data` value objects (BE-06).",
  ],
  [
    "Named client",
    "`Rafelo::Core::UpstreamClient`, the only object that performs HTTP to an upstream, with timeouts, a call budget and trace propagation (BE-05, BE-16).",
  ],
  [
    "Props",
    "The server-built values a page receives. Props objects are pure and build every URL through `context.urls`; they carry only what the viewer may see (BE-04, CT-10, ARCH-10).",
  ],
  [
    "Page envelope",
    "The shared top-level keys of every page: `data`, `meta`, `query`, `pagination`, `can`, plus shared `auth`, `trace`, `app`, `nav` and `errors` (CT-01).",
  ],
  [
    "Permission key",
    "`<prefix>:<resource>:<action>`, for example `billing:invoice:read`, generated as Ruby constants and TypeScript from the module's `config/permissions.yml` (BE-03).",
  ],
  [
    "Canary",
    "A fixture that a guard must reject (or accept) so CI proves the guard still fires. Every custom enforcement rule has a canary (TS-07).",
  ],
  [
    "Guard file",
    "A configuration file whose change needs a person's approval, such as a cop, ESLint rule, budget or baseline (WF-04).",
  ],
  [
    "Kernel update",
    "`bin/kernel_update`, the two-pass three-way merge of a new Rafelo release into an adopted app (GEN-07).",
  ],
  [
    "Buddhist Era",
    "In `th`, years shown or typed are Gregorian + 543; the wire stays Gregorian ISO 8601 (FE-20).",
  ],
];
write(
  join(referenceRoot, "glossary.md"),
  `${frontmatter({
    title: "Glossary",
    description: "The terms used across the guides and the rules.",
    tableOfContents: false,
  })}These are the terms the guides and rules use. Each entry points back to the rule that defines it.

${glossaryTerms.map(([term, meaning]) => `**${term}.** ${meaning}`).join("\n\n")}
`,
);

const versionsBody = `This site is built from the repository at **VERSION ${facts.version}**. The latest release tag is **${facts.latestTag ?? `v${facts.version}`}**.

## Release history

GitHub Releases are the changelog: [rafelo releases](https://github.com/yutna/rafelo/releases). \`VERSION\` holds the release being prepared; the release pull request sets it and CI proves the release (\`script/ci/release --check\`, WF-05).

## Updating an adopted app

An adopted app records the release it came from in \`KERNEL_VERSION\` and merges each release with \`bin/kernel_update\` (\`GEN-07\`). The CI adoption job adopts N-1, updates to N, and runs the full gate.
`;
write(
  join(referenceRoot, "versions.md"),
  `${frontmatter({
    title: "Versions and changelog",
    description: "The current release and where the changelog lives.",
    tableOfContents: false,
  })}${versionsBody}`,
);

const referenceIndexBody = `Reference is for looking things up, not reading in order. Each rule page links back to the guides that use it.

## Look up

- [Rules by family](rules/)
- [Decisions · ADRs](decisions/)
- [Enforcement matrix](enforcement/)
- [Page contract](contracts/)
- [CLI and generators](generators/)
- [Glossary](glossary/)
- [Versions and changelog](versions/)

## Architecture pages

${referencePages.map((page) => `- [${page.title}](${page.slug}/): ${page.description}`).join("\n")}
`;
write(
  join(referenceRoot, "index.md"),
  `${frontmatter({
    title: "Reference",
    description:
      "Look things up: rules, decisions, generators, enforcement, contracts, glossary and versions.",
    tableOfContents: false,
  })}${referenceIndexBody}`,
);

// ---------- Markdown versions + llms.txt ----------

function convertFigureMarkup(markup) {
  const boxes = [
    ...markup.matchAll(
      /<div class="bp-box[^"]*">\s*<span class="bp-box-kicker mono">([\s\S]*?)<\/span>\s*<b>([\s\S]*?)<\/b>\s*<span>([\s\S]*?)<\/span>\s*<\/div>/g,
    ),
  ];
  if (boxes.length > 0) {
    return boxes
      .map(([, kicker, title, note]) => {
        const k = decodeEntities(kicker).trim();
        const t = decodeEntities(title).trim();
        const n = decodeEntities(note).trim();
        return `- **${t}**${n ? ` — ${n}` : ""}${k ? ` *(${k})*` : ""}`;
      })
      .join("\n");
  }
  return decodeEntities(
    markup
      .replace(/<[^>]+>/g, " ")
      .replace(/\s+/g, " ")
      .trim(),
  );
}

function mdxToMarkdown(text, filePath) {
  const { data, body } = readFrontmatter(text);
  let markdown = body;
  markdown = markdown.replace(/^import .*$/gm, "");
  markdown = markdown.replace(
    /<RequestFlowFigure\s*\/>/g,
    "**FIG. 1 · ONE REQUEST, LEFT TO RIGHT**\n\nBrowser → Rails BFF → Gateway → Upstream API. Props flow back to the browser.",
  );
  markdown = markdown.replace(
    /<SliceFigure\s*\/>/g,
    "**FIG. 4 · WHAT `rafelo:page` CREATES**\n\n`bin/rails generate rafelo:page billing invoices` → Rails, Frontend, Copy, Contract, Tests.",
  );
  markdown = markdown.replace(
    /<DocsFigure caption="([^"]*)">([\s\S]*?)<\/DocsFigure>/g,
    (_, caption, inner) => `**${caption}**\n\n${convertFigureMarkup(inner)}`,
  );
  markdown = markdown.replace(/<QuickstartCommand index=\{(\d+)\}[^>]*\/>/g, (_, index) => {
    const command = facts.quickstart.commands[Number(index)];
    return command ? `\`\`\`sh\n${command}\n\`\`\`` : "";
  });
  markdown = markdown.replace(
    /<RuleChip id="([A-Z]+-\d+)"\s*\/>|\[\[([A-Z]+-\d+)\]\]/g,
    (_, first, second) => first ?? second,
  );
  markdown = markdown.replace(
    /<Checkpoint[^>]*>([\s\S]*?)<\/Checkpoint>/g,
    (_, inner) => `> **Checkpoint · you should see.** ${inner.trim()}`,
  );
  markdown = markdown.replace(/<FileTree items=\{\[([\s\S]*?)\]\}[^>]*\/>/g, (_, raw) => {
    const rows = [
      ...raw.matchAll(
        /\{\s*(?:mark:\s*"([^"]+)",\s*)?path:\s*"([^"]+)"(?:,\s*indent:\s*(\d+))?\s*\}/g,
      ),
    ];
    const listing = rows
      .map(([, mark, path, indent]) => `${"  ".repeat(Number(indent ?? 0))}${mark ?? " "} ${path}`)
      .join("\n");
    return `\`\`\`text\n${listing}\n\`\`\``;
  });
  markdown = markdown.replace(
    /<WhyNote[^>]*rules=\{\[([^\]]*)\]\}[^>]*>([\s\S]*?)<\/WhyNote>/g,
    (_, rulesRaw, inner) => {
      const rules = [...rulesRaw.matchAll(/"([^"]+)"/g)].map((m) => m[1]);
      const bodyText = stripTags(inner).trim();
      return `> **Why it works this way.** ${bodyText}\n>\n> Rules: ${rules.join(", ")}`;
    },
  );
  markdown = stripTags(markdown);
  markdown = decodeEntities(markdown);
  markdown = markdown.replace(/\n{3,}/g, "\n\n").trim();

  const meta = [];
  const title = String(data.title ?? "");
  meta.push(`# ${title}`);
  const details = [];
  if (data.group) {
    const group = findGroup(String(data.group));
    if (group && data.step) {
      details.push(`Guide: ${group.title} step ${data.step} of ${group.steps.length}`);
    } else if (group) {
      details.push(`Guide: ${group.title}`);
    }
  }
  if (data.outcome) details.push(String(data.outcome));
  if (data.time) details.push(`Time: ${data.time}`);
  if (data.level !== undefined) details.push(`Level: ${data.level}`);
  if (data.needs) details.push(`Needs: ${data.needs}`);
  if (details.length > 0) meta.push("", `_${details.join(" · ")}_`);
  return `${meta.join("\n")}\n\n${markdown}\n`;
}

const publicDocsRoot = join(publicRoot, "docs");
rmSync(publicDocsRoot, { recursive: true, force: true });
mkdirSync(join(publicDocsRoot, "reference"), { recursive: true });

// Guide markdown pages.
for (const group of guideGroups) {
  for (const step of group.steps) {
    const sourcePath = join(docsRoot, group.id, `${step.slug}.mdx`);
    let source;
    try {
      source = readFileSync(sourcePath, "utf8");
    } catch {
      continue;
    }
    const markdown = mdxToMarkdown(source, sourcePath);
    write(join(publicDocsRoot, group.id, `${step.slug}.md`), markdown);
  }
}

// Docs home markdown.
const homeMarkdown = `# Rafelo docs

Rafelo is a Rails template for backend-for-frontend apps. Start with a running app in fifteen minutes, then build one real feature end to end, and learn the rest one task at a time. The rules are here when you need them, not before.

${guideGroups
  .map(
    (group) => `## ${group.number} · ${group.title} · L${group.level} · ${group.time}

${group.promise}

${group.steps
  .map((step, index) => `- [${step.title}](${BASE}docs/${group.id}/${step.slug}.md) (${step.time})`)
  .join("\n")}`,
  )
  .join("\n\n")}

## What you get on day one

${dayOneCards.map((card) => `- **${card.title}**: ${card.body} (${card.chip})`).join("\n")}

## Reference

${referencePages.map((page) => `- [${page.title}](${BASE}docs/reference/${page.slug}/)`).join("\n")}

## For AI agents

${forAiEntries.map((entry) => `- ${entry.label}${entry.href ? `: ${entry.href.startsWith("http") ? entry.href : BASE + entry.href}` : ""}`).join("\n")}
`;
write(join(publicDocsRoot, "..", "docs.md"), homeMarkdown);

// Reference markdown files (raw repository copies + generated reference pages).
for (const page of referencePages) {
  write(
    join(publicDocsRoot, "reference", `${page.slug}.md`),
    read(`docs/architecture/${page.file}`),
  );
}
for (const page of generatedReferencePages) {
  const source = readFileSync(join(referenceRoot, `${page.slug}.md`), "utf8");
  if (page.slug === "index") {
    write(join(publicDocsRoot, "reference", "index.md"), referenceIndexBody);
  } else if (page.slug === "rules") {
    write(join(publicDocsRoot, "reference", "rules.md"), rulesPageBody);
  } else if (page.slug === "glossary") {
    write(
      join(publicDocsRoot, "reference", "glossary.md"),
      `# Glossary\n\n${glossaryTerms.map(([term, meaning]) => `**${term}.** ${meaning}`).join("\n\n")}\n`,
    );
  } else if (page.slug === "versions") {
    write(
      join(publicDocsRoot, "reference", "versions.md"),
      `# Versions and changelog\n\n${versionsBody}`,
    );
  } else {
    const { body } = readFrontmatter(source);
    write(join(publicDocsRoot, "reference", `${page.slug}.md`), body);
  }
}

// Docs guide markdown files listed in reading order for llms.txt.
let llms = `# Rafelo

> Rafelo is a Rails 8.1 template for backend-for-frontend apps. Rails owns sessions, edge authorization, page props, i18n and every upstream call; React renders pages through Inertia; PostgreSQL holds only what the BFF owns. It ships ${facts.rules.total} numbered rules in ${facts.rules.families.length} families, ${facts.decisions.total} recorded decisions and ${facts.taskSkills.total} task skills for AI agents.

## Guides

`;
for (const group of guideGroups) {
  llms += `### ${group.number} · ${group.title} (L${group.level}, ${group.time})\n\n${group.promise}\n\n`;
  llms += group.steps
    .map((step) => `- [${step.title}](${BASE}docs/${group.id}/${step.slug}.md) — ${step.time}`)
    .join("\n");
  llms += "\n\n";
}
llms += `## Reference

`;
llms += [...generatedReferencePages.filter((page) => page.slug !== "index"), ...referencePages]
  .map(
    (page) => `- [${page.title}](${BASE}docs/reference/${page.slug}.md): ${page.description ?? ""}`,
  )
  .join("\n");
llms += `

## Docs site

- [Documentation home](${BASE}docs/)
- [llms-full.txt](${BASE}llms-full.txt)
`;
write(join(publicRoot, "llms.txt"), llms);

// llms-full.txt: every guide and reference page in one file.
let full = `# Rafelo — full documentation\n\nSource: ${BASE}\n\n${homeMarkdown}\n\n`;
for (const group of guideGroups) {
  for (const step of group.steps) {
    const markdownPath = join(publicDocsRoot, group.id, `${step.slug}.md`);
    try {
      full += `\n\n---\n\n${readFileSync(markdownPath, "utf8")}`;
    } catch {
      // Missing page omitted.
    }
  }
}
for (const page of generatedReferencePages) {
  if (page.slug === "index") continue;
  full += `\n\n---\n\n${readFileSync(join(publicDocsRoot, "reference", `${page.slug}.md`), "utf8")}`;
}
for (const page of referencePages) {
  full += `\n\n---\n\n# ${page.title}\n\n${readFileSync(join(publicDocsRoot, "reference", `${page.slug}.md`), "utf8")}`;
}
write(join(publicRoot, "llms-full.txt"), full);

console.log(
  `reference: ${referencePages.length} reference pages, ${guideFiles.length} guide markdown pages, llms.txt and llms-full.txt`,
);
