#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import ts from "typescript";

// TS-04 text and CSS selectors. Role queries and their accessible names are
// owned by the ESLint rule `rafelo/role-name-from-i18n`; this script does not
// duplicate that check (see #1713). The AST ignores comments and strings, so a
// comment naming a selector is not a finding (#1140).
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
const FORBIDDEN_BY =
  /^(?:get|query|find)(?:All)?By(?:Text|LabelText|PlaceholderText|DisplayValue|Title|AltText)$/;
const FORBIDDEN_NAMES = new Set([
  "getByLabel",
  "getByPlaceholder",
  "getByAltText",
  "getByTitle",
  "locator",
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
      if (name && (FORBIDDEN_NAMES.has(name) || FORBIDDEN_BY.test(name))) {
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
