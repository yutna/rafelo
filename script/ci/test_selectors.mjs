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
// the always-selector methods below. Methods returning Page or Frame feed the
// receiver-chain resolver below (#2009).
function playwrightTypeNames(node) {
  if (!node) return [];
  if (ts.isParenthesizedTypeNode(node)) return playwrightTypeNames(node.type);
  if (ts.isUnionTypeNode(node)) return node.types.flatMap(playwrightTypeNames);
  if (ts.isTypeReferenceNode(node) && ts.isIdentifier(node.typeName)) {
    return [node.typeName.text];
  }
  return [];
}

function playwrightMethodSets() {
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
  const selectorMethods = new Set();
  const chainMethods = new Set();
  for (const statement of source.statements) {
    if (!ts.isInterfaceDeclaration(statement)) continue;
    if (statement.name.text !== "Page" && statement.name.text !== "Frame") continue;
    for (const member of statement.members) {
      if (!ts.isMethodSignature(member)) continue;
      const name = member.name.getText(source);
      const returns = playwrightTypeNames(member.type);
      if (returns.includes("Page") || returns.includes("Frame")) chainMethods.add(name);
      if (member.parameters.length === 0) continue;
      const first = member.parameters[0];
      if (!ts.isIdentifier(first.name)) continue;
      if (
        first.name.text === "selector" ||
        (name === "dragAndDrop" && first.name.text === "source")
      ) {
        selectorMethods.add(name);
      }
    }
  }
  if (selectorMethods.size === 0) {
    console.error(
      "test_selectors: found no Playwright selector methods in the installed declarations",
    );
    process.exit(1);
  }
  return { selectorMethods, chainMethods };
}

const { selectorMethods: PAGE_SELECTOR_METHODS, chainMethods: CHAIN_RETURNING_METHODS } =
  playwrightMethodSets();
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

// TS-04 receiver resolution (#2009): a Playwright page/frame fixture reaches a
// call through a destructured callback parameter ({ page: p }), a local alias
// (const p = page), or a Page/Frame-returning chain (page.frame(...)). Follow
// TypeScript's lexical scopes instead of checking the receiver's spelling.
function makeScope(parent) {
  return { parent, bindings: new Map() };
}

function bindPattern(pattern, scope, playwrightType) {
  if (!pattern) return;
  if (ts.isIdentifier(pattern)) {
    scope.bindings.set(
      pattern.text,
      playwrightType || PLAYWRIGHT_RECEIVERS.has(pattern.text)
        ? { kind: "fixture" }
        : { kind: "parameter" },
    );
    return;
  }
  if (ts.isObjectBindingPattern(pattern)) {
    for (const element of pattern.elements) {
      if (element.dotDotDotToken) continue;
      let key = null;
      if (element.propertyName) {
        if (ts.isIdentifier(element.propertyName) || ts.isStringLiteral(element.propertyName)) {
          key = element.propertyName.text;
        }
      } else if (ts.isIdentifier(element.name)) {
        key = element.name.text;
      }
      const fixture = Boolean(key && PLAYWRIGHT_RECEIVERS.has(key));
      if (fixture && ts.isIdentifier(element.name)) {
        scope.bindings.set(element.name.text, { kind: "fixture" });
      } else {
        bindPattern(element.name, scope, fixture || playwrightType);
      }
    }
    return;
  }
  if (ts.isArrayBindingPattern(pattern)) {
    for (const element of pattern.elements) {
      if (ts.isBindingElement(element)) bindPattern(element.name, scope, playwrightType);
    }
  }
}

function bindParameter(parameter, scope) {
  const typeNames = playwrightTypeNames(parameter.type);
  bindPattern(parameter.name, scope, typeNames.includes("Page") || typeNames.includes("Frame"));
}

function bindVariables(statements, scope) {
  for (const statement of statements) {
    if (!ts.isVariableStatement(statement)) continue;
    for (const declaration of statement.declarationList.declarations) {
      if (!ts.isIdentifier(declaration.name)) continue;
      scope.bindings.set(
        declaration.name.text,
        declaration.initializer
          ? { kind: "alias", expression: declaration.initializer, scope }
          : { kind: "variable" },
      );
    }
  }
}

function resolvePlaywrightIdentifier(identifier, scope, seen) {
  for (let current = scope; current; current = current.parent) {
    const binding = current.bindings.get(identifier.text);
    if (!binding) continue;
    if (binding.kind === "fixture") return true;
    if (binding.kind === "alias") {
      if (seen.has(binding)) return false;
      seen.add(binding);
      return expressionIsPlaywright(binding.expression, binding.scope, seen);
    }
    return false;
  }
  // A bare snippet or an unannotated global fixture still names `page`/`frame`.
  return PLAYWRIGHT_RECEIVERS.has(identifier.text);
}

function expressionIsPlaywright(expression, scope, seen = new Set()) {
  if (!expression) return false;
  if (ts.isIdentifier(expression)) {
    return resolvePlaywrightIdentifier(expression, scope, seen);
  }
  if (ts.isCallExpression(expression)) {
    const callee = expression.expression;
    if (ts.isPropertyAccessExpression(callee) || ts.isElementAccessExpression(callee)) {
      const name = calleeName(callee);
      if (name && CHAIN_RETURNING_METHODS.has(name)) {
        return expressionIsPlaywright(callee.expression, scope, seen);
      }
    }
  }
  return false;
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
  let scope = makeScope(null);
  function visit(node) {
    if (ts.isSourceFile(node) || ts.isBlock(node)) {
      const outer = scope;
      scope = makeScope(outer);
      bindVariables(node.statements, scope);
      for (const statement of node.statements) visit(statement);
      scope = outer;
      return;
    }
    if (ts.isFunctionLike(node) && node.body) {
      const outer = scope;
      scope = makeScope(outer);
      for (const parameter of node.parameters) bindParameter(parameter, scope);
      visit(node.body);
      scope = outer;
      return;
    }
    if (ts.isCallExpression(node)) {
      const name = calleeName(node.expression);
      const receiver = calleeReceiver(node.expression);
      const playwrightPage = receiver && expressionIsPlaywright(receiver, scope);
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
