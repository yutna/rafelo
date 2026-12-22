// Fails when the resolved ESLint config sets parserOptions.project: type-aware
// rules may run only through projectService, so lint stays affected-only
// (09_enforcement.md, TS-07). `npm run lint` runs this before ESLint.
//
// The file set is every TypeScript file ESLint would lint under the root: the
// walk prunes only `.git` and `node_modules`, enters every readable directory
// and keeps each file ESLint's own configuration and ignore test accept, so
// neither a name-scoped `files` config nor a directory-name list can hide one
// (#1177, #2040, #2058). The probe covers only symlinks and unreadable
// directories. The report is in byte order, proven by discovery.mts's unit
// test rather than the host's readdir order (#1164, #2041).
import { existsSync, opendirSync, statSync } from "node:fs";
import { join, relative, resolve } from "node:path";

import { ESLint } from "eslint";

import { ReadError, SymlinkError, discoverSourceFiles } from "./discovery.mts";

// One source for the source-file extensions and the probe suffice (#2058).
const SOURCE_EXTENSIONS = ["ts", "tsx", "mts", "cts"];
const SOURCE_FILE = new RegExp(`\\.(?:${SOURCE_EXTENSIONS.join("|")})$`);
// ESLint's flat-config file names. The check only proves one exists; ESLint's
// own loader decides which one wins, so the check cannot disagree with it.
const CONFIG_NAMES = [
  "eslint.config.js",
  "eslint.config.mjs",
  "eslint.config.cjs",
  "eslint.config.ts",
  "eslint.config.mts",
  "eslint.config.cts",
];
// ESLint always ignores these two, so pruning them by name is exact.
const SKIP_DIRECTORIES = new Set([".git", "node_modules"]);

function fail(reason) {
  console.error(`eslint_config: ${reason}; checked 0 (TS-07)`);
  process.exit(1);
}

function statFile(path, label) {
  try {
    return statSync(path);
  } catch (error) {
    fail(`cannot read ${label} ${path}: ${error.message}`);
  }
}

function readEntries(directory) {
  const handle = opendirSync(directory);
  const entries = [];
  try {
    for (let entry = handle.readSync(); entry !== null; entry = handle.readSync()) {
      entries.push(entry);
    }
  } finally {
    handle.closeSync();
  }
  return entries;
}

let root = process.cwd();
let configPath = null;
let filePath = null;

const args = process.argv.slice(2);
function valueFor(option, index) {
  const value = args[index + 1];
  if (value === undefined || value.startsWith("--") || value.trim() === "") {
    fail(`${option} needs a value`);
  }
  return value;
}
for (let index = 0; index < args.length; index += 1) {
  const arg = args[index];
  if (arg === "--root") {
    root = valueFor(arg, index);
    index += 1;
  } else if (arg === "--config") {
    configPath = valueFor(arg, index);
    index += 1;
  } else if (arg === "--file") {
    filePath = valueFor(arg, index);
    index += 1;
  } else fail(`unknown argument ${arg}`);
}

root = resolve(root);
if (!existsSync(root)) fail(`root does not exist: ${root}`);
const rootStat = statFile(root, "root");
if (!rootStat.isDirectory()) fail(`root is not a directory: ${root}`);

if (!configPath && !CONFIG_NAMES.some((name) => existsSync(join(root, name)))) {
  fail(`no ESLint configuration under ${root}`);
}

const eslintOptions = { cwd: root };
if (configPath) {
  // An explicit config is read under the root like --file, so a caller that
  // passes both cannot silently load the current directory's config (TS-07).
  configPath = resolve(root, configPath);
  if (!existsSync(configPath)) fail(`config does not exist: ${configPath}`);
  if (!statFile(configPath, "config").isFile()) fail(`config is not a file: ${configPath}`);
  eslintOptions.overrideConfigFile = configPath;
}

const eslint = new ESLint(eslintOptions);

function scopeName(path) {
  const segments = path.split(/[\\/]/);
  if (segments.length === 1) return "root";
  if (segments[0] === "engines" && segments.length > 2) return `engines/${segments[1]}`;
  return segments[0];
}

// Used only for symlinks and directories whose read failed, where the contents
// cannot be filtered per file: a probe that ESLint does not ignore keeps the
// symlink refused or the read error reported, while an ESLint-ignored tmp/,
// vendor/ or public/ tree is skipped without being read (#2053, #2058).
async function lintedDirectory(directory) {
  for (const extension of SOURCE_EXTENSIONS) {
    let ignored;
    try {
      ignored = await eslint.isPathIgnored(join(directory, `probe.${extension}`));
    } catch {
      // Fail closed: descend and let the read or the file's config report it.
      return true;
    }
    if (!ignored) return true;
  }
  return false;
}

async function discoveredScopes() {
  let files;
  try {
    files = await discoverSourceFiles({
      root,
      readdir: readEntries,
      isIgnored: (path) => eslint.isPathIgnored(path),
      linted: lintedDirectory,
      sourceFile: SOURCE_FILE,
      skip: SKIP_DIRECTORIES,
    });
  } catch (error) {
    if (error instanceof SymlinkError) {
      fail(
        `symlink ${relative(root, error.path)} is not followed; ` +
          "replace it with a real file or directory",
      );
    }
    if (error instanceof ReadError) {
      fail(`cannot read ${relative(root, error.path)}: ${error.message}`);
    }
    fail(`cannot read ${root}: ${error.message}`);
  }

  const byScope = new Map();
  for (const file of files) {
    const scope = scopeName(relative(root, file));
    if (!byScope.has(scope)) byScope.set(scope, []);
    byScope.get(scope).push(file);
  }
  return [...byScope.entries()].map(([name, scopeFiles]) => ({ name, files: scopeFiles }));
}

let scopes;
if (filePath) {
  const file = resolve(root, filePath);
  if (!existsSync(file)) fail(`file does not exist: ${file}`);
  if (!statFile(file, "file").isFile()) fail(`file is not a file: ${file}`);

  let ignored;
  try {
    ignored = await eslint.isPathIgnored(file);
  } catch (error) {
    fail(`${relative(root, file)}: ${error.message}`);
  }
  if (ignored) fail(`${relative(root, file)} is ignored by ESLint`);
  scopes = [{ name: relative(root, file), files: [file] }];
} else {
  scopes = await discoveredScopes();
}
if (scopes.length === 0) fail(`no TypeScript file under ${root}`);

let checkedFiles = 0;
let checkedScopes = 0;

for (const scope of scopes) {
  let resolved = 0;
  for (const file of scope.files) {
    let config;
    try {
      config = await eslint.calculateConfigForFile(file);
    } catch (error) {
      fail(`${relative(root, file)}: ${error.message}`);
    }
    if (config === undefined) fail(`${relative(root, file)} is ignored by ESLint`);

    const project = config?.languageOptions?.parserOptions?.project;
    // `project: false` and `null` are valid, non-type-aware settings; only a
    // truthy, string or array project switches typescript-eslint to
    // whole-project type checking (TS-07, #2046).
    if (project !== undefined && project !== false && project !== null) {
      fail(
        `${relative(root, file)} sets parserOptions.project; ` +
          "use projectService so lint stays affected-only (09_enforcement.md)",
      );
    }

    resolved += 1;
    checkedFiles += 1;
  }
  if (resolved > 0) checkedScopes += 1;
}

if (checkedFiles === 0) fail(`no lintable TypeScript file under ${root}`);

console.log(
  `eslint_config: checked ${checkedFiles} file${checkedFiles === 1 ? "" : "s"} across ` +
    `${checkedScopes} scope${checkedScopes === 1 ? "" : "s"}; parserOptions.project absent`,
);
