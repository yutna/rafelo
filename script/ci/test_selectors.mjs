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
// receiver-chain resolver below, and Browser/BrowserContext Page factories
// feed awaited explicit page fixtures (#2009, #2977).
function playwrightTypeNames(node) {
  if (!node) return [];
  if (ts.isParenthesizedTypeNode(node)) return playwrightTypeNames(node.type);
  if (ts.isUnionTypeNode(node)) return node.types.flatMap(playwrightTypeNames);
  if (ts.isTypeReferenceNode(node) && ts.isIdentifier(node.typeName)) {
    return [node.typeName.text];
  }
  return [];
}

function playwrightTypeContains(node, names) {
  if (!node) return false;
  if (ts.isParenthesizedTypeNode(node)) return playwrightTypeContains(node.type, names);
  if (ts.isUnionTypeNode(node) || ts.isIntersectionTypeNode(node)) {
    return node.types.some((type) => playwrightTypeContains(type, names));
  }
  if (ts.isTypeReferenceNode(node)) {
    if (ts.isIdentifier(node.typeName) && names.has(node.typeName.text)) return true;
    return (node.typeArguments ?? []).some((argument) => playwrightTypeContains(argument, names));
  }
  return false;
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
  const factoryMethods = new Set();
  const pageOrFrame = new Set(["Page", "Frame"]);
  for (const statement of source.statements) {
    if (!ts.isInterfaceDeclaration(statement)) continue;
    const interfaceName = statement.name.text;
    if (interfaceName === "Browser" || interfaceName === "BrowserContext") {
      for (const member of statement.members) {
        if (!ts.isMethodSignature(member)) continue;
        if (playwrightTypeContains(member.type, pageOrFrame)) {
          factoryMethods.add(member.name.getText(source));
        }
      }
      continue;
    }
    if (interfaceName !== "Page" && interfaceName !== "Frame") continue;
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
  return { selectorMethods, chainMethods, factoryMethods };
}

const {
  selectorMethods: PAGE_SELECTOR_METHODS,
  chainMethods: CHAIN_RETURNING_METHODS,
  factoryMethods: PAGE_FACTORY_METHODS,
} = playwrightMethodSets();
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

// TS-04 receiver resolution (#2009, #2977): a Playwright page/frame fixture
// reaches a call through a destructured callback parameter ({ page: p }), a
// local, assigned, loop or destructured alias, an awaited browser/context
// factory (await browser.newPage()), a TypeScript wrapper, or a Page/Frame
// returning chain (page.frame(...)). Follow TypeScript's lexical scopes with a
// fail-closed fallback to the page/frame receiver name when an alias cannot be
// modelled.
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

function bindVariableName(name, initializer, scope) {
  if (ts.isIdentifier(name)) {
    scope.bindings.set(
      name.text,
      initializer ? { kind: "alias", expression: initializer, scope } : { kind: "variable" },
    );
    return;
  }
  if (ts.isObjectBindingPattern(name)) {
    for (const element of name.elements) {
      if (element.dotDotDotToken) continue;
      let key = null;
      if (element.propertyName) {
        if (ts.isIdentifier(element.propertyName) || ts.isStringLiteral(element.propertyName)) {
          key = element.propertyName.text;
        }
      } else if (ts.isIdentifier(element.name)) {
        key = element.name.text;
      }
      if (key && PLAYWRIGHT_RECEIVERS.has(key) && ts.isIdentifier(element.name)) {
        scope.bindings.set(element.name.text, { kind: "fixture" });
      } else {
        bindVariableName(element.name, null, scope);
      }
    }
    return;
  }
  if (ts.isArrayBindingPattern(name)) {
    const unwrapped = initializer ? unwrapExpression(initializer) : null;
    const elements =
      unwrapped && ts.isArrayLiteralExpression(unwrapped) ? unwrapped.elements : null;
    let index = 0;
    for (const element of name.elements) {
      if (!ts.isBindingElement(element)) {
        index += 1;
        continue;
      }
      let elementInitializer = null;
      if (elements) {
        if (index < elements.length && !ts.isSpreadElement(elements[index])) {
          elementInitializer = elements[index];
        }
      } else if (initializer && iterableContainsPlaywright(initializer, scope)) {
        elementInitializer = initializer;
      }
      if (element.dotDotDotToken && initializer && iterableContainsPlaywright(initializer, scope)) {
        elementInitializer = initializer;
      }
      bindVariableName(element.name, elementInitializer, scope);
      index += 1;
    }
  }
}

function bindVariables(statements, scope) {
  for (const statement of statements) {
    if (!ts.isVariableStatement(statement)) continue;
    for (const declaration of statement.declarationList.declarations) {
      bindVariableName(declaration.name, declaration.initializer, scope);
    }
  }
}

function bindLoopVariable(initializer, iterable, scope) {
  if (!initializer) return;
  const name = ts.isVariableDeclarationList(initializer)
    ? initializer.declarations[0].name
    : initializer;
  if (!name) return;
  const playwright = iterableContainsPlaywright(iterable, scope);
  if (ts.isIdentifier(name)) {
    scope.bindings.set(name.text, playwright ? { kind: "fixture" } : { kind: "variable" });
    return;
  }
  bindVariableName(name, playwright ? iterable : null, scope);
}

function findBinding(name, scope) {
  for (let current = scope; current; current = current.parent) {
    const binding = current.bindings.get(name);
    if (binding) return binding;
  }
  return null;
}

function unwrapExpression(expression) {
  let current = expression;
  while (current) {
    if (
      ts.isParenthesizedExpression(current) ||
      ts.isAsExpression(current) ||
      ts.isTypeAssertionExpression(current) ||
      ts.isNonNullExpression(current) ||
      ts.isSatisfiesExpression(current) ||
      ts.isAwaitExpression(current)
    ) {
      current = current.expression;
      continue;
    }
    break;
  }
  return current;
}

function resolvePlaywrightIdentifier(identifier, scope, seen) {
  const binding = findBinding(identifier.text, scope);
  if (!binding) return PLAYWRIGHT_RECEIVERS.has(identifier.text);
  if (binding.kind === "fixture") return true;
  if (binding.kind === "alias") {
    if (!seen.has(binding)) {
      seen.add(binding);
      if (expressionIsPlaywright(binding.expression, binding.scope, seen)) return true;
    }
  }
  return PLAYWRIGHT_RECEIVERS.has(identifier.text);
}

function expressionIsPlaywright(expression, scope, seen = new Set()) {
  const node = unwrapExpression(expression);
  if (!node) return false;
  if (ts.isIdentifier(node)) {
    return resolvePlaywrightIdentifier(node, scope, seen);
  }
  if (ts.isCallExpression(node)) {
    const callee = node.expression;
    if (ts.isPropertyAccessExpression(callee) || ts.isElementAccessExpression(callee)) {
      const name = calleeName(callee);
      if (name && PAGE_FACTORY_METHODS.has(name)) return true;
      if (name && CHAIN_RETURNING_METHODS.has(name)) {
        return expressionIsPlaywright(callee.expression, scope, seen);
      }
    }
  }
  return false;
}

function iterableContainsPlaywright(expression, scope) {
  const node = unwrapExpression(expression);
  if (!node) return false;
  if (ts.isArrayLiteralExpression(node)) {
    return node.elements.some((element) =>
      ts.isSpreadElement(element)
        ? iterableContainsPlaywright(element.expression, scope)
        : expressionIsPlaywright(element, scope),
    );
  }
  return expressionIsPlaywright(node, scope);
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
    if (ts.isForOfStatement(node)) {
      visit(node.expression);
      const outer = scope;
      scope = makeScope(outer);
      bindLoopVariable(node.initializer, node.expression, scope);
      visit(node.statement);
      scope = outer;
      return;
    }
    if (
      ts.isBinaryExpression(node) &&
      node.operatorToken.kind === ts.SyntaxKind.EqualsToken &&
      ts.isIdentifier(node.left)
    ) {
      const binding = findBinding(node.left.text, scope);
      if (binding) {
        const wasPlaywright = expressionIsPlaywright(node.left, scope);
        const isPlaywright = expressionIsPlaywright(node.right, scope);
        if (isPlaywright) {
          binding.kind = "fixture";
        } else if (!wasPlaywright) {
          binding.kind = "alias";
          binding.expression = node.right;
          binding.scope = scope;
        }
      }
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
