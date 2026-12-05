#!/usr/bin/env node
// TS-07: derive every file the local ESLint rules read at module load.
//
// A regex over `readFileSync(new URL("..."))` only covers one shape. This
// helper parses each `script/ci/eslint/*.mjs` with espree (the parser ESLint
// itself uses, already in the stack) and resolves every readFileSync argument
// to a repository path. An argument it cannot resolve fails loudly, so a new
// read shape cannot silently drop out of the lint cache key.
import { readFileSync, statSync } from "node:fs";
import { dirname, isAbsolute, relative, resolve, sep } from "node:path";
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
  let ast;
  try {
    ast = espree.parse(source, { ecmaVersion: "latest", sourceType: "module", loc: true });
  } catch (error) {
    fail(`${relative(root, file)}: cannot parse: ${error.message}`);
  }
  if (file !== configPath) localModules.push(file);

  const constants = new Map();
  walk(ast, (node) => {
    if (node.type === "VariableDeclarator" && node.id?.type === "Identifier" && node.init) {
      constants.set(node.id.name, node.init);
    }
  });

  walk(ast, (node) => {
    if (node.type !== "CallExpression" || !isReadFileSync(node.callee)) return;

    const paths = resolveArgument(node.arguments[0], file, constants, 0);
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

console.log(JSON.stringify({ inputs: [...inputs].sort() }, null, 2));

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

function isReadFileSync(callee) {
  if (callee?.type === "Identifier" && callee.name === "readFileSync") return true;
  if (
    callee?.type === "MemberExpression" &&
    !callee.computed &&
    callee.property?.name === "readFileSync"
  ) {
    return true;
  }
  return false;
}

function resolveArgument(node, file, constants, depth) {
  if (!node || depth > 8) return null;

  if (node.type === "Identifier") {
    const init = constants.get(node.name);
    return init ? resolveArgument(init, file, constants, depth + 1) : null;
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
    return resolveArgument(target, file, constants, depth + 1);
  }

  if (
    node.type === "CallExpression" &&
    node.callee?.type === "Identifier" &&
    (node.callee.name === "join" || node.callee.name === "resolve")
  ) {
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
      const resolved = resolveArgument(argument, file, constants, depth + 1);
      if (!resolved || resolved.length !== 1) return null;
      parts.push(resolved[0]);
    }
    if (parts.length === 0) return null;
    const base = isAbsolute(parts[0]) ? parts[0] : resolve(root, parts[0]);
    return [resolve(base, ...parts.slice(1))];
  }

  if (node.type === "BinaryExpression" && node.operator === "+") {
    const left = literalText(node.left, constants, 0);
    const right = literalText(node.right, constants, 0);
    if (left !== null && right !== null) return [resolve(dirname(file), left + right)];
    return null;
  }

  return null;
}

function literalText(node, constants, depth) {
  if (!node || depth > 8) return null;
  if (node.type === "Identifier") {
    const init = constants.get(node.name);
    return init ? literalText(init, constants, depth + 1) : null;
  }
  if (node.type === "Literal" && typeof node.value === "string") return node.value;
  if (node.type === "TemplateLiteral" && node.expressions.length === 0) {
    return node.quasis[0].value.cooked;
  }
  if (node.type === "BinaryExpression" && node.operator === "+") {
    const left = literalText(node.left, constants, depth + 1);
    const right = literalText(node.right, constants, depth + 1);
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
