#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ts from "typescript";

// TS-04 text and CSS selectors. Role queries and their accessible names are
// owned by the ESLint rule `rafelo/role-name-from-i18n`; this script does not
// duplicate that check (see #1713). Playwright's selector-taking methods are
// read from its own type declarations, not a hand-written deny-list (#1993).
// The AST ignores comments and strings, so a comment naming a selector is not
// a finding (#1140).
let root = process.cwd();
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === "--root" && args[index + 1]) {
    root = args[index + 1];
    index += 1;
  }
}
root = path.resolve(root);
if (!fs.existsSync(root) || !fs.statSync(root).isDirectory()) {
  console.error(`test_selectors: root does not exist: ${root}`);
  process.exit(1);
}

const TEST_PATTERNS = [
  /^app\/frontend\/.*\.test\.tsx?$/,
  /^e2e\/.*\.ts$/,
  /^engines\/[^/]+\/app\/frontend\/.*\.test\.tsx?$/,
  /^engines\/[^/]+\/e2e\/.*\.ts$/,
];

const SCRIPT_ROOT = path.resolve(fileURLToPath(new URL("../..", import.meta.url)));
const PLAYWRIGHT_TYPES = path.join(
  SCRIPT_ROOT,
  "node_modules",
  "playwright-core",
  "types",
  "types.d.ts",
);

// Playwright's deprecated selector methods (page.click, page.$, page.fill,
// page.waitForSelector, ...) are not a list to maintain here: read the
// installed package's own declarations and take every Page/Frame method whose
// first parameter is `selector`. A selector on a locator chain is caught by
// the always-selector methods below.
function playwrightSelectorMethods() {
  if (!fs.existsSync(PLAYWRIGHT_TYPES)) {
    console.error(
      `test_selectors: cannot read Playwright declarations at ${PLAYWRIGHT_TYPES}; ` +
        "install the dev dependencies before running this guard",
    );
    process.exit(1);
  }

  const source = ts.createSourceFile(
    PLAYWRIGHT_TYPES,
    fs.readFileSync(PLAYWRIGHT_TYPES, "utf8"),
    ts.ScriptTarget.Latest,
    true,
  );
  const methods = new Set();
  for (const statement of source.statements) {
    if (!ts.isInterfaceDeclaration(statement)) continue;
    if (statement.name.text !== "Page" && statement.name.text !== "Frame") continue;
    for (const member of statement.members) {
      if (!ts.isMethodSignature(member) || member.parameters.length === 0) continue;
      const first = member.parameters[0];
      if (!ts.isIdentifier(first.name)) continue;
      const name = member.name.getText(source);
      if (
        first.name.text === "selector" ||
        (name === "dragAndDrop" && first.name.text === "source")
      ) {
        methods.add(name);
      }
    }
  }
  if (methods.size === 0) {
    console.error(
      "test_selectors: found no Playwright selector methods in the installed declarations",
    );
    process.exit(1);
  }
  return methods;
}

const PAGE_SELECTOR_METHODS = playwrightSelectorMethods();
const ALWAYS_SELECTOR_METHODS = new Set(["locator", "frameLocator", "dragAndDrop"]);
const PLAYWRIGHT_RECEIVERS = new Set(["page", "frame"]);
const FORBIDDEN_BY =
  /^(?:get|query|find)(?:All)?By(?:Text|LabelText|PlaceholderText|DisplayValue|Title|AltText)$/;
const FORBIDDEN_NAMES = new Set([
  "getByLabel",
  "getByPlaceholder",
  "getByAltText",
  "getByTitle",
  "querySelector",
  "querySelectorAll",
]);
const MESSAGE =
  "bad-selector: use a role query with an i18n name from a test_i18n module, or a test id (TS-04)";

const files = [];
function walk(directory) {
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    if (entry.name === "node_modules" || entry.name === ".git") continue;
    const full = path.join(directory, entry.name);
    if (entry.isDirectory()) {
      walk(full);
      continue;
    }
    const relative = path.relative(root, full).split(path.sep).join("/");
    if (TEST_PATTERNS.some((pattern) => pattern.test(relative))) {
      files.push([full, relative]);
    }
  }
}
walk(root);
files.sort((left, right) => (left[1] < right[1] ? -1 : left[1] > right[1] ? 1 : 0));
if (files.length === 0) {
  console.error(`test_selectors: no test files found under ${root}`);
  process.exit(1);
}

function calleeName(callee) {
  if (ts.isIdentifier(callee)) return callee.text;
  if (ts.isPropertyAccessExpression(callee)) return callee.name.text;
  if (ts.isElementAccessExpression(callee) && ts.isStringLiteral(callee.argumentExpression)) {
    return callee.argumentExpression.text;
  }
  return null;
}

function calleeReceiver(callee) {
  if (ts.isPropertyAccessExpression(callee) || ts.isElementAccessExpression(callee)) {
    return callee.expression;
  }
  return null;
}

let findings = 0;
function report(relative, line) {
  console.log(`${relative}:${line}: ${MESSAGE}`);
  findings += 1;
}

for (const [file, relative] of files) {
  const text = fs.readFileSync(file, "utf8");
  const kind = relative.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const source = ts.createSourceFile(relative, text, ts.ScriptTarget.Latest, true, kind);
  const lines = new Set();
  function visit(node) {
    if (ts.isCallExpression(node)) {
      const name = calleeName(node.expression);
      const receiver = calleeReceiver(node.expression);
      const playwrightPage =
        receiver && ts.isIdentifier(receiver) && PLAYWRIGHT_RECEIVERS.has(receiver.text);
      // A bare helper such as `dragAndDrop(...)` is not a locator chain; the
      // locator-only names apply to member calls only (#2004).
      const memberCall =
        ts.isPropertyAccessExpression(node.expression) ||
        ts.isElementAccessExpression(node.expression);
      if (
        name &&
        ((playwrightPage && PAGE_SELECTOR_METHODS.has(name)) ||
          (memberCall && ALWAYS_SELECTOR_METHODS.has(name)) ||
          FORBIDDEN_NAMES.has(name) ||
          FORBIDDEN_BY.test(name))
      ) {
        lines.add(source.getLineAndCharacterOfPosition(node.getStart(source)).line + 1);
      }
    }
    ts.forEachChild(node, visit);
  }
  visit(source);
  for (const line of [...lines].sort((a, b) => a - b)) {
    report(relative, line);
  }
}

console.error(`test_selectors: checked ${files.length} test files; findings=${findings}`);
process.exit(findings === 0 ? 0 : 1);
