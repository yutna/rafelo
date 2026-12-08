import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";

import {
  aiFiles,
  checkCitations,
  checkEnvelopeTable,
  checkGenerated,
  checkHeldBack,
  checkMatrix,
  checkPackConflicts,
  checkPaths,
  collectDefinitions,
  heldBackRows,
  heldBackTable,
  PACK_CONFLICTS,
  PACK_VERSION,
  recordValueTerms,
  rewriteGenerated,
  rewriteHeldBack,
  tableCells,
  type Definition,
  type Finding,
} from "./lib";
import { PACK_SKILLS } from "./pack_skills";

let cases = 0;
let failures = 0;

function expectFinding(name: string, findings: Finding[], pattern: RegExp): void {
  cases += 1;
  if (!findings.some((finding) => pattern.test(finding.message))) {
    failures += 1;
    console.error(
      `docs:canary: ${name}: expected ${pattern}, got ${JSON.stringify(findings.map((finding) => finding.message))}`,
    );
  }
}

function expectNone(name: string, findings: Finding[]): void {
  cases += 1;
  if (findings.length > 0) {
    failures += 1;
    console.error(
      `docs:canary: ${name}: expected no findings, got ${JSON.stringify(findings.map((finding) => finding.message))}`,
    );
  }
}

function expect(name: string, condition: boolean): void {
  cases += 1;
  if (!condition) {
    failures += 1;
    console.error(`docs:canary: ${name}: expected true`);
  }
}

const at = (findings: Finding[], file: string): Finding[] =>
  findings.filter((finding) => finding.file === file);

// A mutation case that no longer changes the fixture would pass vacuously;
// fail loudly instead so a fixture reword cannot silently stop testing it.
function mutate(text: string, from: string, to: string): string {
  if (!from || !text.includes(from)) {
    throw new Error(`docs:canary: fixture phrase is gone: ${from}`);
  }
  return text.replace(from, to);
}

function rule(id: string, strength = "MUST", decision = "ADR-01"): string {
  return `### ${id} — Title (${strength} · ${decision})\n`;
}

function adr(id: string, status = "Accepted"): string {
  return `### ${id} — Title\n\nStatus: ${status}\n`;
}

function matrix(id: string, status = "enforced"): string {
  return `| ${id} | tool | ${status} |\n`;
}

function definitions(files: { file: string; text: string }[]): Map<string, Definition> {
  return collectDefinitions(files).definitions;
}

// Definitions and citations.
const baseDefinitions = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: rule("ARCH-01") + "\n" + adr("ADR-01") },
]);
expectNone("valid definitions and matrix", [
  ...baseDefinitions.findings,
  ...checkMatrix(matrix("ARCH-01"), baseDefinitions.definitions).findings,
]);

const duplicate = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: rule("ARCH-01") + rule("ARCH-01") },
]);
expectFinding("duplicate id", duplicate.findings, /defined more than once/);

const fenced = collectDefinitions([
  {
    file: "docs/architecture/01_test.md",
    text: "```text\n" + rule("ARCH-01") + "```\n" + rule("ARCH-02"),
  },
]);
expect(
  "heading inside a fence is not a definition",
  !fenced.definitions.has("ARCH-01") && fenced.definitions.has("ARCH-02"),
);

const badHeading = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: "### ARCH-01 — Title without a decision\n" },
]);
expectFinding("bad rule heading", badHeading.findings, /does not end with its strength/);

const unknownStrength = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: rule("ARCH-01", "ALWAYS") },
]);
expectFinding("unknown strength", unknownStrength.findings, /does not state/);

const missingAdr = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: rule("ARCH-01", "MUST", "ADR-99") },
]);
expectFinding("undefined decision", missingAdr.findings, /cites undefined ADR-99/);

const noDefinitions = collectDefinitions([
  { file: "docs/architecture/01_test.md", text: "Nothing here\n" },
]);
expectFinding("no definitions", noDefinitions.findings, /no rule or ADR definition was found/);

const ruleDefinitions = definitions([
  { file: "docs/architecture/01_test.md", text: rule("ARCH-01") + adr("ADR-01") },
]);
expectFinding(
  "rule without a row",
  checkMatrix("", ruleDefinitions).findings,
  /0 enforcement rows/,
);
expectFinding(
  "rule with two rows",
  checkMatrix(matrix("ARCH-01") + matrix("ARCH-01"), ruleDefinitions).findings,
  /2 enforcement rows/,
);
expectFinding(
  "row without a definition",
  checkMatrix(matrix("ARCH-09"), ruleDefinitions).findings,
  /has a row but no definition/,
);
expectFinding(
  "unknown status",
  checkMatrix(matrix("ARCH-01", "sometimes"), ruleDefinitions).findings,
  /unknown enforcement status/,
);
expectNone(
  "status with a scope",
  checkMatrix(matrix("ARCH-01", "enforced (plan features: verify when adopting)"), ruleDefinitions)
    .findings,
);

const superseded = collectDefinitions([
  {
    file: "docs/architecture/01_test.md",
    text: rule("ARCH-01") + adr("ADR-01") + adr("ADR-02", "Superseded by ADR-01"),
  },
]);
expectNone("superseded definition", superseded.findings);
expectFinding(
  "superseded citation",
  checkCitations(
    [{ file: "docs/architecture/02_test.md", text: "See ADR-02." }],
    superseded.definitions,
  ).findings,
  /ADR-02 is superseded by ADR-01/,
);
expectFinding(
  "unknown citation",
  checkCitations(
    [{ file: "docs/architecture/02_test.md", text: "See ARCH-99." }],
    superseded.definitions,
  ).findings,
  /ARCH-99 is cited but not defined/,
);

// Paths.
const root = mkdtempSync(join(tmpdir(), "rafelo-docs-canary-"));
try {
  for (const path of [
    "script/ci/exists",
    "engines/core/lib/present.rb",
    "config/locales/en.yml",
    ".github/workflows/ci.yml",
  ]) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), "canary\n");
  }
  mkdirSync(join(root, "template", ".github", "workflows"), { recursive: true });
  writeFileSync(join(root, "template", ".github", "workflows", "pull_request.yml"), "canary\n");

  const topic = (text: string) => [
    { file: "docs/architecture/01_test.md", text, kind: "topic" as const },
  ];
  const instruction = (text: string) => [{ file: "AGENTS.md", text, kind: "instruction" as const }];
  const noIgnore = { ignored: () => false };

  expectNone(
    "existing extensionless script path",
    checkPaths(root, topic("`script/ci/exists`"), noIgnore).findings,
  );
  expectFinding(
    "missing extensionless script path",
    checkPaths(root, topic("`script/ci/missing`"), noIgnore).findings,
    /script\/ci\/missing/,
  );
  expectFinding(
    "missing kernel path",
    checkPaths(root, topic("`engines/core/lib/missing.rb`"), noIgnore).findings,
    /engines\/core\/lib\/missing/,
  );
  expectNone(
    "gitignored path",
    checkPaths(root, topic("`script/ci/ignored`"), { ignored: () => true }).findings,
  );
  expectNone(
    "illustrative engine path in a topic",
    checkPaths(root, topic("`engines/example_orders/missing.rb`"), noIgnore).findings,
  );
  expectNone(
    "engine-relative config path in a topic",
    checkPaths(root, topic("`config/locales/en.yml`"), noIgnore).findings,
  );
  expectFinding(
    "instruction missing config path",
    checkPaths(root, instruction("`config/missing.yml`"), noIgnore).findings,
    /config\/missing.yml/,
  );
  expectNone(
    "payload .github path",
    checkPaths(root, topic("`.github/workflows/pull_request.yml`"), noIgnore).findings,
  );
  expectFinding(
    "missing payload .github path",
    checkPaths(root, topic("`.github/workflows/missing.yml`"), noIgnore).findings,
    /missing.yml/,
  );
} finally {
  rmSync(root, { recursive: true, force: true });
}

// AI instruction entries and skill front matter.
const aiRoot = mkdtempSync(join(tmpdir(), "rafelo-docs-ai-"));
try {
  const skill = (directory: string, text: string) => {
    mkdirSync(join(aiRoot, ".opencode", "skills", directory), { recursive: true });
    writeFileSync(join(aiRoot, ".opencode", "skills", directory, "SKILL.md"), text);
  };
  mkdirSync(join(aiRoot, "docs"), { recursive: true });
  writeFileSync(join(aiRoot, "docs", "opencode.md"), "Use `bin/ci`.\n");
  skill("good", "---\nname: good\ndescription: Use when checking a skill.\n---\n\n# Good\n");

  const config = {
    ai_instruction_files: [".opencode/skills/good/SKILL.md", "docs/opencode.md"],
  };
  const valid = aiFiles(aiRoot, config);
  expectNone("valid skill entry", valid.findings);
  expect("valid skill file is read", valid.files.includes(".opencode/skills/good/SKILL.md"));

  const missing = aiFiles(aiRoot, {
    ...config,
    ai_instruction_files: [".opencode/skills/missing/SKILL.md"],
  });
  expectFinding("missing skill entry", missing.findings, /matches no file/);

  skill("bad", "---\nname: other\ndescription: Use when checking a skill.\n---\n\n# Bad\n");
  expectFinding(
    "skill name mismatch",
    aiFiles(aiRoot, { ai_instruction_files: [".opencode/skills/bad/SKILL.md"] }).findings,
    /name must match/,
  );

  skill("nodesc", "---\nname: nodesc\n---\n\n# No description\n");
  expectFinding(
    "skill without a description",
    aiFiles(aiRoot, {
      ai_instruction_files: [".opencode/skills/nodesc/SKILL.md"],
    }).findings,
    /missing a description/,
  );

  skill("nofront", "# No front matter\n");
  expectFinding(
    "skill without front matter",
    aiFiles(aiRoot, {
      ai_instruction_files: [".opencode/skills/nofront/SKILL.md"],
    }).findings,
    /no front matter/,
  );

  skill(
    "unlisted",
    "---\nname: unlisted\ndescription: Use when checking a skill.\n---\n\n# Unlisted\n",
  );
  expectFinding(
    "unlisted skill",
    aiFiles(aiRoot, config).findings,
    /skill is not listed in ai_instruction_files/,
  );
  for (const directory of ["unlisted", "bad", "nodesc", "nofront"]) {
    rmSync(join(aiRoot, ".opencode", "skills", directory), { recursive: true, force: true });
  }

  const packSkill = (
    directory: string,
    pack = "object-oriented-design-skills",
    version = PACK_VERSION,
  ) =>
    `---\nname: ${directory}\ndescription: Use when checking a skill.\nmetadata:\n  version: ${version}\n  pack: ${pack}\n---\n\n# Pack\n`;

  const [pinnedPath] = PACK_SKILLS;
  const pinnedDirectory = pinnedPath.split("/")[2];
  skill(pinnedDirectory, packSkill(pinnedDirectory));
  expectNone("unlisted pinned pack skill", aiFiles(aiRoot, config).findings);

  skill(
    "oo-custom",
    "---\nname: oo-custom\ndescription: Use when checking a skill.\n---\n\n# Project\n",
  );
  expectFinding(
    "unlisted oo- project skill",
    at(aiFiles(aiRoot, config).findings, ".opencode/skills/oo-custom/SKILL.md"),
    /skill is not listed in ai_instruction_files/,
  );

  skill("oo-copy", packSkill("oo-copy"));
  expectFinding(
    "unlisted copied pack metadata skill",
    at(aiFiles(aiRoot, config).findings, ".opencode/skills/oo-copy/SKILL.md"),
    /skill is not listed in ai_instruction_files/,
  );

  skill("oo-other", packSkill("oo-other", "other-pack"));
  expectFinding(
    "unlisted other-pack skill",
    at(aiFiles(aiRoot, config).findings, ".opencode/skills/oo-other/SKILL.md"),
    /skill is not listed in ai_instruction_files/,
  );

  const staleVersion = new RegExp(
    `pinned pack skill is version 0\\.16\\.0, expected ${PACK_VERSION}`,
  );
  skill("oo-stale", packSkill("oo-stale", "object-oriented-design-skills", "0.16.0"));
  expectFinding(
    "unlisted stale pack skill",
    at(aiFiles(aiRoot, config).findings, ".opencode/skills/oo-stale/SKILL.md"),
    staleVersion,
  );

  skill("oo-stale-listed", packSkill("oo-stale-listed", "object-oriented-design-skills", "0.16.0"));
  expectFinding(
    "listed stale pack skill",
    at(
      aiFiles(aiRoot, {
        ai_instruction_files: [".opencode/skills/oo-stale-listed/SKILL.md"],
      }).findings,
      ".opencode/skills/oo-stale-listed/SKILL.md",
    ),
    staleVersion,
  );
  for (const directory of [
    "unlisted",
    "bad",
    "nodesc",
    "nofront",
    pinnedDirectory,
    "oo-custom",
    "oo-copy",
    "oo-other",
    "oo-stale",
    "oo-stale-listed",
  ]) {
    rmSync(join(aiRoot, ".opencode", "skills", directory), { recursive: true, force: true });
  }
} finally {
  rmSync(aiRoot, { recursive: true, force: true });
}

// Pack-versus-project conflicts: each row carries a skill, a project rule or
// ADR, and a resolution; a missing row, a rule-less row, and an empty or
// placeholder resolution each fail.
const packTable = (rows: string[]) => `## Pack versus project\n\n${rows.join("\n")}\n\n## Next\n`;
const packRows = PACK_CONFLICTS.map((name) => `| \`${name}\` | ARCH-05 | the resolution |`);
expectNone("pack conflicts section", checkPackConflicts(packTable(packRows)));
expectFinding(
  "missing pack conflict",
  checkPackConflicts(packTable(packRows.slice(1))),
  /resolved pack conflict is missing/,
);
expectFinding("missing pack section", checkPackConflicts("# Guide\n"), /section is missing/);
expectFinding(
  "pack conflict without a rule",
  checkPackConflicts(
    packTable([`| \`${PACK_CONFLICTS[0]}\` | none | the resolution |`, ...packRows.slice(1)]),
  ),
  /has no project rule or ADR/,
);
expectFinding(
  "pack conflict with a placeholder rule",
  checkPackConflicts(
    packTable([`| \`${PACK_CONFLICTS[0]}\` | TODO-99 | the resolution |`, ...packRows.slice(1)]),
  ),
  /names unknown rule or ADR TODO-99/,
);
expectFinding(
  "pack conflict with a known and a placeholder rule",
  checkPackConflicts(
    packTable([
      `| \`${PACK_CONFLICTS[0]}\` | ARCH-05, FOO-12 | the resolution |`,
      ...packRows.slice(1),
    ]),
  ),
  /names unknown rule or ADR FOO-12/,
);
expectFinding(
  "pack conflict with an empty resolution",
  checkPackConflicts(
    packTable([`| \`${PACK_CONFLICTS[0]}\` | ARCH-05 |  |`, ...packRows.slice(1)]),
  ),
  /has no resolution/,
);
expectFinding(
  "pack conflict with a placeholder resolution",
  checkPackConflicts(
    packTable([`| \`${PACK_CONFLICTS[0]}\` | ARCH-05 | — |`, ...packRows.slice(1)]),
  ),
  /has no resolution/,
);
expectFinding(
  "too few pack conflict rows",
  checkPackConflicts(packTable(packRows.slice(0, 15))),
  /names 15 of the 16 pack conflicts/,
);

// Generated table.
const start = "<!-- generated:envelope:start -->";
const end = "<!-- generated:envelope:end -->";
const stale = `# Contracts\n\n${start}\n| Field | Shape | Required |\n| --- | --- | --- |\n| stale | table | no |\n${end}\n`;
expectFinding("stale generated table", checkGenerated(stale), /stale; run npm run docs:generate/);
const fresh = rewriteGenerated(stale);
expectNone("fresh generated table", checkGenerated(fresh));
expect("fresh table contains the auth field", fresh.includes("`auth`"));

// Held-back table (WF-06).
const heldBackPkg = {
  dependencies: { react: "19.3.1" },
  devDependencies: { "react-dom": "19.3.1", vite: "8.3.7" },
};
const heldBackConfig = {
  packageRules: [
    { groupName: "react", matchPackageNames: ["react", "react-dom"] },
    {
      description: "React 20 is not supported",
      matchPackageNames: ["react", "react-dom"],
      allowedVersions: "<20",
    },
  ],
};
const heldBack = heldBackRows(heldBackConfig, heldBackPkg);
expectNone("valid held-back rules", heldBack.findings);
const heldBackMarkup = `<!-- generated:held-back:start -->\n${heldBackTable(heldBack.rows ?? [])}\n<!-- generated:held-back:end -->\n`;
expectNone(
  "fresh held-back table",
  checkHeldBack(heldBackMarkup, heldBackTable(heldBack.rows ?? [])),
);
expectFinding(
  "stale held-back table",
  checkHeldBack(
    heldBackMarkup.replace("React 20 is not supported", "old reason"),
    heldBackTable(heldBack.rows ?? []),
  ),
  /held-back table is stale/,
);
expect(
  "held-back table names the pinned version",
  heldBackTable(heldBack.rows ?? []).includes("| `react`, `react-dom` | 19.3.1 |"),
);
expectFinding(
  "held-back rule without a description",
  heldBackRows(
    { packageRules: [{ matchPackageNames: ["react"], allowedVersions: "<20" }] },
    heldBackPkg,
  ).findings,
  /without a description/,
);
expectFinding(
  "held-back rule without matchPackageNames",
  heldBackRows({ packageRules: [{ description: "why", allowedVersions: "<20" }] }, heldBackPkg)
    .findings,
  /without matchPackageNames/,
);
const heldBackRewritten = rewriteHeldBack(
  heldBackMarkup,
  "| Package | Pinned | Why |\n| --- | --- | --- |\n| `react` | 19.3.1 | why |",
);
expect(
  "held-back rewrite keeps the markers",
  heldBackRewritten.includes("<!-- generated:held-back:start -->") &&
    heldBackRewritten.includes("| `react` | 19.3.1 | why |"),
);

// CT-01 table parity (CT-09). The mutation cases run on a self-contained
// canonical table: docs/architecture/04_contracts.md is app-owned
// (kernel_update keeps a customized copy), so the kernel's cases must not
// depend on its prose. The real doc is still checked unchanged below.
const ct01Fixture = `### CT-01 — The page envelope

| Key | Type | Purpose |
| --- | --- | --- |
| \`data\` | object | The page's content. |
| \`meta\` | object | Non-content details. |
| \`query\` | object | The normalized query. |
| \`pagination\` | object or \`null\` | The page's pagination. |
| \`can\` | object | Capabilities. |
| \`auth\` | object | Shared: \`viewer\` (\`id\`, \`name\`) or \`null\`. |
| \`trace\` | object | Shared: \`requestId\` and \`traceId\`. |
| \`app\` | object | Shared: \`name\`, \`locale\`, \`locales\`, \`localeHrefs\`, \`timeZone\`, \`homeHref\`, \`signInHref\`. |
| \`nav\` | array | Shared: entries with a \`key\`, a \`label\`, a \`path\`, an \`icon\`, and \`current\` (ARCH-06). |
| \`errors\` | object | Shared: field key to a message. |
`;
const ct01 = readFileSync("docs/architecture/04_contracts.md", "utf8");
expectNone("CT-01 table matches the shared props schema", checkEnvelopeTable(ct01));
expectNone(
  "CT-01 canonical fixture matches the shared props schema",
  checkEnvelopeTable(ct01Fixture),
);
// The row reader: optional leading and trailing borders, an escaped pipe in a
// cell, and a borderless row whose last cell ends in an escaped pipe.
expect("table row with both borders", tableCells("| a | b |").join(",") === "a,b");
expect("table row without a leading border", tableCells("a | b |").join(",") === "a,b");
expect("table row without a trailing border", tableCells("| a | b").join(",") === "a,b");
expect("table row without either border", tableCells("a | b").join(",") === "a,b");
expect(
  "table row whose last cell ends in an escaped pipe",
  tableCells("| a | b \\|").join(",") === "a,b |",
);
expect(
  "table row whose last cell ends in an escaped backslash before the border",
  tableCells("| a | b \\\\|").join(",") === "a,b \\",
);
expect(
  "table row with an escaped pipe inside a cell",
  tableCells("| a | field \\| note | c |").join(",") === "a,field | note,c",
);
expectNone(
  "CT-01 borderless row ending in an escaped pipe",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `errors` | object | Shared: field key to a message. |",
      "| `errors` | object | Shared: field key to a message \\|",
    ),
  ),
);
expectNone(
  "CT-01 borderless row with no escaped pipe",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `trace` | object | Shared: `requestId` and `traceId`. |",
      "| `trace` | object | Shared: `requestId` and `traceId`.",
    ),
  ),
);
expectNone(
  "CT-01 row without a leading border",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `trace` | object | Shared: `requestId` and `traceId`. |",
      "`trace` | object | Shared: `requestId` and `traceId`. |",
    ),
  ),
);
expectNone(
  "CT-01 borderless first data row",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `data` | object | The page's content. |",
      "`data` | object | The page's content. |",
    ),
  ),
);
const borderlessCt01 = ct01Fixture
  .split("\n")
  .map((line) => line.replace(/^\|\s*/, "").replace(/\s*\|$/, ""))
  .join("\n");
expectNone("CT-01 table with no row borders", checkEnvelopeTable(borderlessCt01));
expectNone(
  "CT-01 backticked header row",
  checkEnvelopeTable(mutate(ct01Fixture, "| Key | Type | Purpose |", "| `Key` | Type | Purpose |")),
);
expectFinding(
  "CT-01 table without a delimiter row",
  checkEnvelopeTable(mutate(ct01Fixture, "| --- | --- | --- |\n", "")),
  /the CT-01 envelope table is missing/,
);
expectNone(
  "CT-01 legend table before the envelope table",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| Key | Type | Purpose |",
      "| Name | Meaning | Note |\n| --- | --- | --- |\n| legend | text | note |\n\n| Key | Type | Purpose |",
    ),
  ),
);
expectNone(
  "CT-01 paragraph and second table after the table",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `errors` | object | Shared: field key to a message. |\n",
      "| `errors` | object | Shared: field key to a message. |\nA paragraph after the table.\n| Key | Type | Purpose |\n| --- | --- | --- |\n| `data` | object | duplicate |\n",
    ),
  ),
);
expectNone(
  "CT-01 second table after a blank line",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `errors` | object | Shared: field key to a message. |\n",
      "| `errors` | object | Shared: field key to a message. |\n\n| Key | Type | Purpose |\n| --- | --- | --- |\n| `data` | object | duplicate |\n",
    ),
  ),
);
expectFinding(
  "CT-01 header and delimiter with different cell counts",
  checkEnvelopeTable(mutate(ct01Fixture, "| --- | --- | --- |", "| --- | --- |")),
  /the CT-01 envelope table is missing/,
);
const minimalCt01 = `### CT-01 — The page envelope

| Key | Type | Purpose |
| --- | --- | --- |
| \`data\` | object | The page's content. |
| \`meta\` | object | Non-content details. |
| \`query\` | object | The normalized query. |
| \`pagination\` | object or \`null\` | The page's pagination. |
| \`can\` | object | Capabilities. |
| \`errors\` | object | Shared: field key to a string. |
`;
expectFinding(
  "CT-01 errors row follows the schema value at the call site",
  checkEnvelopeTable(minimalCt01, {
    errors: { type: "object", additionalProperties: { type: "object" } },
  }),
  /does not name the errors value message/,
);
expectNone(
  "CT-01 errors row follows a string record value at the call site",
  checkEnvelopeTable(minimalCt01, {
    errors: { type: "object", additionalProperties: { type: "string" } },
  }),
);
expectFinding(
  "CT-01 type cell with a contradictory parenthetical",
  checkEnvelopeTable(mutate(ct01Fixture, "| `app` | object |", "| `app` | object (array) |")),
  /gives app type "object \(array\)", expected "object"/,
);
expectFinding(
  "CT-01 union type with a contradictory parenthetical",
  checkEnvelopeTable(mutate(ct01Fixture, "object or `null`", "object or `null` (array)")),
  /gives pagination type "object or null \(array\)", expected "object or null"/,
);
expectFinding(
  "CT-01 missing pagination page row",
  checkEnvelopeTable(
    mutate(ct01Fixture, "| `pagination` | object or `null` | The page's pagination. |\n", ""),
  ),
  /missing page key pagination/,
);
expectFinding(
  "CT-01 duplicate page row",
  checkEnvelopeTable(
    mutate(
      ct01Fixture,
      "| `data` | object | The page's content. |",
      "| `data` | object | The page's content. |\n| `data` | object | The page's content. |",
    ),
  ),
  /names data 2 times/,
);
expectNone(
  "CT-01 decorated page-key cell",
  checkEnvelopeTable(mutate(ct01Fixture, "| `data` | object |", "| **`data`** | object |")),
);
expectFinding(
  "CT-01 malformed page-key cell",
  checkEnvelopeTable(mutate(ct01Fixture, "| `data` | object |", "| `data` page | object |")),
  /malformed key cell `data` page/,
);
expect(
  "errors value term follows a string record value",
  recordValueTerms({ type: "object", additionalProperties: { type: "string" } }).join(",") ===
    "string",
);
expect(
  "errors value term follows an object record value",
  recordValueTerms({ type: "object", additionalProperties: { type: "object" } }).join(",") ===
    "object",
);
expect(
  "errors value term is empty without a record value",
  recordValueTerms({ type: "object" }).length === 0,
);
expectFinding(
  "CT-01 table missing app.signInHref",
  checkEnvelopeTable(mutate(ct01Fixture, "`signInHref`", "the sign-in page")),
  /missing app\.signInHref/,
);
expectFinding(
  "CT-01 table missing app.homeHref",
  checkEnvelopeTable(mutate(ct01Fixture, "`homeHref`", "the home page")),
  /missing app\.homeHref/,
);
expectFinding(
  "CT-01 table missing a top-level shared key",
  checkEnvelopeTable(mutate(ct01Fixture, "| `trace` |", "| `traceX` |")),
  /missing shared key trace/,
);
expectFinding(
  "CT-01 table naming an unknown shared key",
  checkEnvelopeTable(mutate(ct01Fixture, "| `trace` |", "| `traceX` |")),
  /unknown shared key traceX/,
);
expectFinding(
  "CT-01 table missing nav.icon",
  checkEnvelopeTable(
    mutate(ct01Fixture, "a `path`, an `icon`, and `current`", "a `path`, and `current`"),
  ),
  /missing nav\.icon/,
);
expectFinding(
  "CT-01 table naming an unknown nav key",
  checkEnvelopeTable(mutate(ct01Fixture, "an `icon`", "an `iconX`")),
  /unknown nav key iconX/,
);
expectFinding(
  "CT-01 table gives errors a wrong type",
  checkEnvelopeTable(mutate(ct01Fixture, "| `errors` | object |", "| `errors` | array |")),
  /gives errors type "array", expected "object"/,
);
expectFinding(
  "CT-01 table gives data a wrong type",
  checkEnvelopeTable(mutate(ct01Fixture, "| `data` | object |", "| `data` | array |")),
  /gives data type "array", expected "object"/,
);
expectFinding(
  "CT-01 table drops the errors value",
  checkEnvelopeTable(mutate(ct01Fixture, "a message", "a value")),
  /does not name the errors value message/,
);
expectNone(
  "CT-01 nav row with a backticked true literal",
  checkEnvelopeTable(mutate(ct01Fixture, "and `current`", "and `current` (`true`)")),
);
expectNone(
  "CT-01 nav row with a backticked false literal",
  checkEnvelopeTable(mutate(ct01Fixture, "and `current`", "and `current` (`false`)")),
);
expectNone(
  "CT-01 app row with a backticked camelCase literal",
  checkEnvelopeTable(mutate(ct01Fixture, "`timeZone`", "`timeZone` (`camelCase`)")),
);
expectNone(
  "CT-01 pagination type with an escaped pipe",
  checkEnvelopeTable(mutate(ct01Fixture, "object or `null`", "object \\| null")),
);
expectNone(
  "CT-01 type cell with a clarifying parenthetical",
  checkEnvelopeTable(
    mutate(ct01Fixture, "| `app` | object |", "| `app` | object (name, locale) |"),
  ),
);
expectNone(
  "CT-01 errors value stated as a string",
  checkEnvelopeTable(mutate(ct01Fixture, "a message", "a translated string")),
);

if (failures > 0) {
  console.error(`docs:canary: checked ${cases} case(s); failures=${failures}`);
  process.exit(1);
}
console.log(`docs:canary: checked ${cases} case(s); failures=0`);
