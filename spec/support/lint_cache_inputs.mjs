#!/usr/bin/env node
// TS-07: derive every file the local ESLint rules read or import at module load.
//
// A regex over `readFileSync(new URL("..."))` only covers one shape, and a
// name-only walk misses aliases and shadowed bindings. This helper parses
// `eslint.config.mjs` and the local modules it imports with espree, resolves
// every identifier through eslint-scope, and maps the readFileSync/path
// imports to their imported names. Every readFileSync argument it cannot
// resolve to a repository path fails loudly, so a new read shape cannot
// silently drop out of the lint cache key.
import { readFileSync, statSync } from "node:fs";
import { dirname, isAbsolute, relative, resolve, sep } from "node:path";
import * as eslintScope from "eslint-scope";
import * as espree from "espree";

let root = process.cwd();
const args = process.argv.slice(2);
for (let index = 0; index < args.length; index += 1) {
  if (args[index] === "--root") {
    root = args[index + 1];
    index += 1;
  }
}
if (!root) fail("--root needs a directory");
root = resolve(root);

const configPath = resolve(root, "eslint.config.mjs");
if (!isFile(configPath)) fail(`no eslint.config.mjs under ${root}`);

const inputs = new Set();
const visited = new Set();
const queue = [configPath];
const localModules = [];
while (queue.length > 0) {
  const file = queue.shift();
  if (visited.has(file)) continue;
  visited.add(file);
  if (!isFile(file)) continue;
  if (!file.endsWith(".mjs") && !file.endsWith(".js")) continue;

  const source = readFileSync(file, "utf8");
  const { ast, references } = parse(file, source);
  if (file !== configPath) localModules.push(file);

  walk(ast, (node) => {
    if (node.type !== "CallExpression" || !isReadFileSync(node.callee, references)) return;

    const paths = resolveArgument(node.arguments[0], file, references, 0);
    if (!paths) {
      fail(
        `${relative(root, file)}:${node.loc.start.line}: cannot resolve the readFileSync argument; ` +
          "teach spec/support/lint_cache_inputs.mjs the new shape or use a literal path",
      );
    }
    for (const path of paths) inputs.add(toRepositoryPath(path));
  });

  for (const node of localImports(ast)) {
    const specifier = node.source?.value;
    if (typeof specifier !== "string" || !specifier.startsWith(".")) continue;

    const target = resolve(dirname(file), specifier);
    if (!isFile(target)) continue;
    if (!target.startsWith(`${root}${sep}`)) {
      fail(`${relative(root, file)}: imports a file outside the repository: ${specifier}`);
    }
    queue.push(target);
  }
}

if (localModules.length === 0) {
  fail(`no local rule module imported by ${relative(root, configPath)}`);
}

for (const file of localModules) inputs.add(toRepositoryPath(file));

console.log(JSON.stringify({ inputs: [...inputs].sort() }, null, 2));

function parse(file, source) {
  let ast;
  try {
    ast = espree.parse(source, {
      ecmaVersion: "latest",
      sourceType: "module",
      loc: true,
      range: true,
    });
  } catch (error) {
    fail(`${relative(root, file)}: cannot parse: ${error.message}`);
  }

  let scopeManager;
  try {
    scopeManager = eslintScope.analyze(ast, {
      ecmaVersion: 2022,
      sourceType: "module",
      optimistic: true,
    });
  } catch (error) {
    fail(`${relative(root, file)}: cannot analyze scopes: ${error.message}`);
  }

  const references = new Map();
  for (const scope of scopeManager.scopes) {
    for (const reference of scope.references) references.set(reference.identifier, reference);
  }
  return { ast, references };
}

function isReadFileSync(callee, references) {
  return resolvesImportMember(callee, references, "fs", "readFileSync", 0, true);
}

function isPathFunction(callee, references) {
  return (
    resolvesImportMember(callee, references, "path", "join", 0, false) ||
    resolvesImportMember(callee, references, "path", "resolve", 0, false)
  );
}

function resolvesImportMember(node, references, moduleName, name, depth, builtin) {
  if (!node || depth > 8) return false;

  if (node.type === "Identifier") {
    if (importedName(node, references, moduleName, name)) return true;

    const variable = references.get(node)?.resolved;
    if (!variable) return builtin && node.name === name;

    return variable.defs.some((definition) => {
      if (definition.type !== "Variable") return false;

      const declarator = definition.node;
      if (!declarator?.init) return false;

      if (declarator.id.type === "Identifier") {
        return (
          resolvesImportMember(declarator.init, references, moduleName, name, depth + 1, false) ||
          namespacedMember(declarator.init, references, moduleName, name)
        );
      }

      if (declarator.id.type === "ObjectPattern") {
        if (!isModuleBinding(declarator.init, references, moduleName)) return false;

        return declarator.id.properties.some((property) => {
          if (property.type !== "Property" || property.computed) return false;
          const key = property.key?.name ?? property.key?.value;
          if (key !== name) return false;
          return property.value?.name === node.name;
        });
      }

      return false;
    });
  }

  if (node.type === "MemberExpression" && !node.computed) {
    return namespacedMember(node, references, moduleName, name);
  }

  return false;
}

function importedName(identifier, references, moduleName, name) {
  const variable = references.get(identifier)?.resolved;
  if (!variable) return false;

  const definition = variable.defs.find((entry) => entry.type === "ImportBinding");
  if (!definition) return false;

  const source = definition.parent?.source?.value;
  if (!isModule(source, moduleName)) return false;
  if (definition.node.type === "ImportNamespaceSpecifier") return false;
  if (definition.node.type === "ImportDefaultSpecifier") return name === "default";

  const imported = definition.node.imported?.name ?? definition.node.imported?.value;
  return imported === name;
}

function namespacedMember(member, references, moduleName, name) {
  if (member.property?.name !== name) return false;
  return isModuleBinding(member.object, references, moduleName);
}

function isModuleBinding(identifier, references, moduleName) {
  if (identifier?.type !== "Identifier") return false;

  const variable = references.get(identifier)?.resolved;
  if (!variable) return false;

  const definition = variable.defs.find((entry) => entry.type === "ImportBinding");
  if (!definition) return false;
  if (
    definition.node.type !== "ImportNamespaceSpecifier" &&
    definition.node.type !== "ImportDefaultSpecifier"
  ) {
    return false;
  }
  return isModule(definition.parent?.source?.value, moduleName);
}

function isModule(source, moduleName) {
  if (typeof source !== "string") return false;
  return source === moduleName || source === `node:${moduleName}`;
}

function resolveArgument(node, file, references, depth) {
  if (!node || depth > 8) return null;

  if (node.type === "Identifier") {
    const variable = references.get(node)?.resolved;
    if (!variable) return null;

    const definition = variable.defs.find((entry) => entry.type === "Variable" && entry.node?.init);
    if (!definition) return null;

    return resolveArgument(definition.node.init, file, references, depth + 1);
  }

  if (node.type === "Literal" && typeof node.value === "string") {
    return [resolve(dirname(file), node.value)];
  }

  if (node.type === "TemplateLiteral" && node.expressions.length === 0) {
    return [resolve(dirname(file), node.quasis[0].value.cooked)];
  }

  if (
    node.type === "NewExpression" &&
    node.callee?.type === "Identifier" &&
    node.callee.name === "URL"
  ) {
    const [target, base] = node.arguments;
    if (!isImportMetaUrl(base)) return null;
    return resolveArgument(target, file, references, depth + 1);
  }

  if (node.type === "CallExpression" && isPathFunction(node.callee, references)) {
    const parts = [];
    for (const argument of node.arguments) {
      if (isImportMetaDirname(argument)) {
        parts.push(dirname(file));
        continue;
      }
      if (argument.type === "Literal" && typeof argument.value === "string") {
        parts.push(argument.value);
        continue;
      }
      if (argument.type === "TemplateLiteral" && argument.expressions.length === 0) {
        parts.push(argument.quasis[0].value.cooked);
        continue;
      }
      const resolved = resolveArgument(argument, file, references, depth + 1);
      if (!resolved || resolved.length !== 1) return null;
      parts.push(resolved[0]);
    }
    if (parts.length === 0) return null;
    const base = isAbsolute(parts[0]) ? parts[0] : resolve(root, parts[0]);
    return [resolve(base, ...parts.slice(1))];
  }

  if (node.type === "BinaryExpression" && node.operator === "+") {
    const left = literalText(node.left, references, 0);
    const right = literalText(node.right, references, 0);
    if (left !== null && right !== null) return [resolve(dirname(file), left + right)];
    return null;
  }

  return null;
}

function literalText(node, references, depth) {
  if (!node || depth > 8) return null;
  if (node.type === "Identifier") {
    const variable = references.get(node)?.resolved;
    const definition = variable?.defs.find(
      (entry) => entry.type === "Variable" && entry.node?.init,
    );
    return definition ? literalText(definition.node.init, references, depth + 1) : null;
  }
  if (node.type === "Literal" && typeof node.value === "string") return node.value;
  if (node.type === "TemplateLiteral" && node.expressions.length === 0) {
    return node.quasis[0].value.cooked;
  }
  if (node.type === "BinaryExpression" && node.operator === "+") {
    const left = literalText(node.left, references, depth + 1);
    const right = literalText(node.right, references, depth + 1);
    return left !== null && right !== null ? left + right : null;
  }
  return null;
}

function isImportMetaUrl(node) {
  return (
    node?.type === "MemberExpression" &&
    !node.computed &&
    node.property?.name === "url" &&
    node.object?.type === "MetaProperty" &&
    node.object.meta?.name === "import" &&
    node.object.property?.name === "meta"
  );
}

function isImportMetaDirname(node) {
  return (
    node?.type === "MemberExpression" &&
    !node.computed &&
    node.property?.name === "dirname" &&
    node.object?.type === "MetaProperty" &&
    node.object.meta?.name === "import" &&
    node.object.property?.name === "meta"
  );
}

function toRepositoryPath(absolute) {
  const path = relative(root, absolute);
  if (path.startsWith("..") || isAbsolute(path)) {
    fail(`a local rule reads a file outside the repository: ${absolute}`);
  }
  return path.split(sep).join("/");
}

function localImports(ast) {
  const found = [];
  walk(ast, (node) => {
    if (
      node.type === "ImportDeclaration" ||
      node.type === "ExportNamedDeclaration" ||
      node.type === "ExportAllDeclaration"
    ) {
      if (node.source) found.push(node);
    }
  });
  return found;
}

function walk(node, visit) {
  if (!node || typeof node !== "object") return;
  if (typeof node.type === "string") visit(node);
  for (const [key, value] of Object.entries(node)) {
    if (key === "parent" || key === "loc" || key === "range") continue;
    if (Array.isArray(value)) {
      for (const child of value) walk(child, visit);
    } else if (value && typeof value === "object") {
      walk(value, visit);
    }
  }
}

function isFile(path) {
  try {
    return statSync(path).isFile();
  } catch {
    return false;
  }
}

function fail(message) {
  console.error(`lint_cache_inputs: ${message}`);
  process.exit(1);
}
