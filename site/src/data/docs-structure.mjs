export const guideGroups = [
  {
    id: "start-here",
    number: 0,
    title: "Start here",
    level: 0,
    time: "5 min",
    promise: "Know what Rafelo is for, and whether it fits.",
    steps: [
      { slug: "what-rafelo-is", title: "What Rafelo is, and what it is not", time: "2 min" },
      { slug: "how-one-request-flows", title: "How one request flows", time: "2 min" },
      { slug: "is-it-right-for-you", title: "Is Rafelo right for your project?", time: "1 min" },
    ],
  },
  {
    id: "quickstart",
    number: 1,
    title: "Quickstart",
    level: 1,
    time: "15 min",
    promise: "A running app with every check green.",
    steps: [
      { slug: "install-prerequisites", title: "Install the two prerequisites", time: "2 min" },
      { slug: "create-your-app", title: "Create your app from the template", time: "4 min" },
      {
        slug: "setup-and-ci",
        title: "Open it in the Dev Container, then run bin/setup and bin/ci",
        time: "4 min",
      },
      {
        slug: "start-and-tour",
        title: "Start it with bin/dev and tour the example engines",
        time: "3 min",
      },
      { slug: "first-change", title: "Make your first change", time: "2 min" },
    ],
  },
  {
    id: "tutorial",
    number: 2,
    title: "Tutorial",
    level: 2,
    time: "about 60 min",
    promise: "Build an invoices feature in a billing module: list, detail, form, tested.",
    steps: [
      { slug: "plan-the-module", title: "Plan the module", time: "5 min" },
      { slug: "generate-module", title: "Generate the module", time: "5 min" },
      { slug: "connect-upstream", title: "Connect your upstream", time: "10 min" },
      { slug: "generate-page", title: "Generate your first page", time: "8 min" },
      { slug: "permissions", title: "Decide who may see it", time: "6 min" },
      { slug: "copy", title: "Write the copy in every language", time: "5 min" },
      { slug: "detail-and-table", title: "Add the detail page and a data table", time: "8 min" },
      { slug: "form", title: "Add a form", time: "8 min" },
      { slug: "check", title: "Check it: bin/check billing", time: "3 min" },
      { slug: "ship", title: "Ship it: bin/ci and a pull request", time: "2 min" },
    ],
  },
  {
    id: "how-to",
    number: 3,
    title: "How-to guides",
    level: 3,
    time: "one task",
    promise: "Pick the task you need; every guide stands alone.",
    steps: [
      { slug: "add-read-page", title: "Add a read page", time: "5 min" },
      { slug: "add-write-action", title: "Add a write action", time: "8 min" },
      {
        slug: "add-design-system-component",
        title: "Add a design-system component",
        time: "8 min",
      },
      { slug: "add-copy", title: "Add copy and translations", time: "5 min" },
      { slug: "share-code", title: "Share code between engines", time: "5 min" },
      { slug: "feature-flags", title: "Put a feature behind a flag", time: "4 min" },
      { slug: "cache-and-jobs", title: "Cache data and run jobs", time: "6 min" },
      { slug: "downloads-and-exports", title: "Add downloads and exports", time: "8 min" },
      { slug: "rename-or-move-module", title: "Rename or move a module", time: "5 min" },
      { slug: "fix-failing-guard", title: "Fix a failing guard", time: "5 min" },
    ],
  },
  {
    id: "working-with-ai",
    number: 4,
    title: "Working with AI",
    level: 2,
    time: "runs alongside",
    promise: "Give an agent the same path a person gets, with the same guards.",
    side: true,
    steps: [
      {
        slug: "how-agents-read-the-project",
        title: "How an agent reads the project",
        time: "3 min",
      },
      { slug: "deliver-request-workflow", title: "The deliver-request workflow", time: "5 min" },
      { slug: "agent-identity", title: "Give the agent its own identity", time: "3 min" },
      { slug: "what-only-a-person-decides", title: "What only a person decides", time: "3 min" },
    ],
  },
  {
    id: "operate",
    number: 5,
    title: "Operate",
    level: 3,
    time: "as you deploy",
    promise: "Deploy, observe, back up and update a Rafelo app.",
    steps: [
      { slug: "deploy-with-kamal", title: "Deploy with Kamal", time: "10 min" },
      { slug: "logs-traces-errors", title: "Read logs, traces and errors", time: "6 min" },
      { slug: "backups", title: "Back up and restore", time: "5 min" },
      { slug: "audit-events", title: "Audit the events that matter", time: "5 min" },
      { slug: "update-the-kernel", title: "Update the kernel", time: "8 min" },
      { slug: "report-a-vulnerability", title: "Report a vulnerability", time: "2 min" },
    ],
  },
  {
    id: "adopt",
    number: 6,
    title: "Adopt into an existing Rails app",
    level: 4,
    time: "one feature at a time",
    promise: "Move an existing Rails app into engines without stopping delivery.",
    steps: [
      { slug: "guards-first", title: "Start with the guards", time: "10 min" },
      { slug: "one-exemplar-module", title: "Move one exemplar module", time: "20 min" },
      {
        slug: "one-feature-per-pull-request",
        title: "Ship one feature per pull request",
        time: "15 min",
      },
    ],
  },
];

export const referenceEntries = [
  { label: "CLI and generators", href: null },
  { label: "Rules by family", href: null },
  { label: "Decisions · ADRs", href: null },
  { label: "Enforcement matrix", href: null },
  { label: "Page contract", href: null },
  { label: "Glossary", href: null },
  { label: "Versions and changelog", href: null },
];

export const forAiEntries = [
  { label: "llms.txt · guides in reading order", href: null },
  { label: "llms-full.txt · every page in one file", href: null },
  { label: "Any page as Markdown: add .md", href: null },
  { label: "AGENTS.md and the 9 task skills", href: null },
];

export const dayOneCards = [
  {
    title: "Guards catch it before merge",
    body: "Cops, ESLint rules and canaries enforce the spec in CI.",
    chip: "TS-07",
  },
  {
    title: "One command, a passing slice",
    body: "rafelo:page writes Rails, React, copy, contract and tests.",
    chip: "GEN-02",
  },
  {
    title: "Tokens never reach the browser",
    body: "Gateways call your APIs server-side, inside a call budget.",
    chip: "SEC-02",
  },
  {
    title: "AI-ready from day one",
    body: "AGENTS.md, engine guides and 9 task skills ship in your repo.",
    chip: "WF-01",
  },
  {
    title: "Updates you can merge",
    body: "bin/kernel_update does a three-way merge of each release.",
    chip: "GEN-07",
  },
  {
    title: "English and Thai built in",
    body: "Every string in every locale; Buddhist Era years in th.",
    chip: "FE-20",
  },
];

export function findGroup(id) {
  return guideGroups.find((group) => group.id === id);
}

export function stepPath(group, step) {
  return `docs/${group.id}/${step.slug}/`;
}

export function groupPath(group) {
  return stepPath(group, group.steps[0]);
}

export function stepNumber(group, slug) {
  return group.steps.findIndex((step) => step.slug === slug) + 1;
}

export function neighbours(group, slug) {
  const groupIndex = guideGroups.findIndex((candidate) => candidate.id === group.id);
  const index = group.steps.findIndex((step) => step.slug === slug);
  const previous =
    index > 0
      ? { group, step: group.steps[index - 1] }
      : groupIndex > 0
        ? {
            group: guideGroups[groupIndex - 1],
            step: guideGroups[groupIndex - 1].steps.at(-1),
          }
        : null;
  const next =
    index < group.steps.length - 1
      ? { group, step: group.steps[index + 1] }
      : groupIndex < guideGroups.length - 1
        ? { group: guideGroups[groupIndex + 1], step: guideGroups[groupIndex + 1].steps[0] }
        : null;
  return { previous, next };
}
