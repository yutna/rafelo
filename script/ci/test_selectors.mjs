#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import ts from "typescript";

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
const FORBIDDEN =
  /\.(?:get|query|find)(?:All)?By(?:Text|LabelText|PlaceholderText|DisplayValue|Title|AltText)\b|\.(?:getByLabel|getByPlaceholder|getByAltText|getByTitle|locator|querySelector(?:All)?)\b/;
const ROLE = /^(?:get|query|find)(?:All)?ByRole$/;
const MESSAGE =
  "bad-selector: use a direct i18nName(...) call from a test_i18n module, or a test id (TS-04)";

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
files.sort((left, right) => left[1].localeCompare(right[1]));
if (files.length === 0) {
  console.error(`test_selectors: no test files found under ${root}`);
  process.exit(1);
}

function unwrap(expression) {
  let current = expression;
  while (
    ts.isParenthesizedExpression(current) ||
    ts.isAsExpression(current) ||
    ts.isSatisfiesExpression(current) ||
    ts.isNonNullExpression(current) ||
    ts.isTypeAssertionExpression(current)
  ) {
    current = current.expression;
  }
  return current;
}

function bindingNames(name) {
  if (ts.isIdentifier(name)) return [name.text];
  return name.elements.flatMap((element) =>
    ts.isBindingElement(element) ? bindingNames(element.name) : [],
  );
}

function buildScopes(source) {
  const scopes = new Map();

  function declare(scope, names, declaration) {
    for (const name of names) scope.declarations.set(name, declaration);
  }

  function declareStatements(scope, statements) {
    for (const statement of statements) {
      if (ts.isVariableStatement(statement)) {
        for (const declaration of statement.declarationList.declarations) {
          declare(scope, bindingNames(declaration.name), { kind: "variable", declaration });
        }
        continue;
      }
      if (ts.isFunctionDeclaration(statement) && statement.name) {
        declare(scope, [statement.name.text], { kind: "function", declaration: statement });
        continue;
      }
      if (!ts.isImportDeclaration(statement) || !statement.importClause) continue;
      const clause = statement.importClause;
      const moduleSpecifier = ts.isStringLiteral(statement.moduleSpecifier)
        ? statement.moduleSpecifier.text
        : "";
      if (clause.name) {
        declare(scope, [clause.name.text], {
          kind: "import",
          module: moduleSpecifier,
          imported: "default",
          namespace: false,
        });
      }
      if (!clause.namedBindings) continue;
      if (ts.isNamespaceImport(clause.namedBindings)) {
        declare(scope, [clause.namedBindings.name.text], {
          kind: "import",
          module: moduleSpecifier,
          imported: null,
          namespace: true,
        });
        continue;
      }
      for (const element of clause.namedBindings.elements) {
        declare(scope, [element.name.text], {
          kind: "import",
          module: moduleSpecifier,
          imported: (element.propertyName ?? element.name).text,
          namespace: false,
        });
      }
    }
  }

  function visit(node, parentScope) {
    if (ts.isSourceFile(node) || ts.isModuleBlock(node)) {
      const scope = { parent: parentScope, declarations: new Map() };
      scopes.set(node, scope);
      declareStatements(scope, node.statements);
      ts.forEachChild(node, (child) => visit(child, scope));
      return;
    }
    if (ts.isFunctionLike(node)) {
      const scope = { parent: parentScope, declarations: new Map() };
      scopes.set(node, scope);
      for (const parameter of node.parameters) {
        declare(scope, bindingNames(parameter.name), { kind: "parameter", declaration: parameter });
      }
      ts.forEachChild(node, (child) => visit(child, scope));
      return;
    }
    if (ts.isBlock(node)) {
      const scope = { parent: parentScope, declarations: new Map() };
      scopes.set(node, scope);
      declareStatements(scope, node.statements);
      ts.forEachChild(node, (child) => visit(child, scope));
      return;
    }
    if (
      (ts.isForStatement(node) || ts.isForOfStatement(node) || ts.isForInStatement(node)) &&
      node.initializer &&
      ts.isVariableDeclarationList(node.initializer)
    ) {
      const scope = { parent: parentScope, declarations: new Map() };
      scopes.set(node, scope);
      for (const declaration of node.initializer.declarations) {
        declare(scope, bindingNames(declaration.name), { kind: "variable", declaration });
      }
      ts.forEachChild(node, (child) => visit(child, scope));
      return;
    }
    if (ts.isCatchClause(node) && node.variableDeclaration) {
      const scope = { parent: parentScope, declarations: new Map() };
      scopes.set(node, scope);
      declare(scope, bindingNames(node.variableDeclaration.name), {
        kind: "variable",
        declaration: node.variableDeclaration,
      });
      ts.forEachChild(node, (child) => visit(child, scope));
      return;
    }
    ts.forEachChild(node, (child) => visit(child, parentScope));
  }

  visit(source, null);

  function resolve(identifier) {
    for (let current = identifier.parent; current; current = current.parent) {
      const scope = scopes.get(current);
      if (!scope) continue;
      const declaration = scope.declarations.get(identifier.text);
      if (declaration) return declaration;
    }
    return null;
  }

  return { resolve };
}

const TEST_I18N_MODULE = /(^|\/)test_i18n$/;

function helperImport(declaration, namespace) {
  if (!declaration || declaration.kind !== "import") return false;
  if (!TEST_I18N_MODULE.test(declaration.module)) return false;
  return namespace
    ? declaration.namespace
    : !declaration.namespace && declaration.imported === "i18nName";
}

function i18nNameCall(value, scopeIndex) {
  if (!ts.isCallExpression(value)) return false;
  const callee = unwrap(value.expression);
  if (ts.isIdentifier(callee)) {
    return helperImport(scopeIndex.resolve(callee), false);
  }
  const namespaceObject =
    ts.isPropertyAccessExpression(callee) && callee.name.text === "i18nName"
      ? callee.expression
      : ts.isElementAccessExpression(callee) &&
          ts.isStringLiteral(callee.argumentExpression) &&
          callee.argumentExpression.text === "i18nName"
        ? callee.expression
        : null;
  if (!namespaceObject) return false;
  const object = unwrap(namespaceObject);
  if (!ts.isIdentifier(object)) return false;
  return helperImport(scopeIndex.resolve(object), true);
}

function hasName(call, scopeIndex) {
  if (call.arguments.length < 2) return false;
  const options = unwrap(call.arguments[1]);
  if (!ts.isObjectLiteralExpression(options)) return false;
  for (const property of options.properties) {
    if (!ts.isPropertyAssignment(property) && !ts.isShorthandPropertyAssignment(property)) continue;
    const key = property.name;
    if (!ts.isIdentifier(key) || key.text !== "name") continue;
    const value = ts.isShorthandPropertyAssignment(property)
      ? property.name
      : unwrap(property.initializer);
    return i18nNameCall(value, scopeIndex);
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
  const scopeIndex = buildScopes(source);
  const lines = new Set();
  text.split(/\r?\n/).forEach((line, index) => {
    if (FORBIDDEN.test(line)) lines.add(index + 1);
  });
  function visit(node) {
    if (ts.isCallExpression(node)) {
      const expression = node.expression;
      const role = ts.isPropertyAccessExpression(expression)
        ? expression.name.text
        : ts.isIdentifier(expression)
          ? expression.text
          : null;
      if (role && ROLE.test(role) && !hasName(node, scopeIndex)) {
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
