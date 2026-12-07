// Discovery for `check_config.mjs`: the set of TypeScript files is whatever
// ESLint's own configuration and ignore decisions accept, never a list of
// directory names that drifts from `eslint .` (#1177, #2040). The walk and the
// sort are functions of an injected directory reader and ignore test, so their
// set and their order are unit-tested without depending on the host's readdir
// order (#1164, #2041).

import { join } from "node:path";

/** The part of Node's Dirent the walk needs. */
export interface DirectoryEntry {
  name: string;
  isDirectory(): boolean;
  isSymbolicLink(): boolean;
}

export interface DiscoveryOptions {
  root: string;
  /** Reads one directory. The caller owns the handle; order is not trusted. */
  readdir(directory: string): DirectoryEntry[];
  /** True when ESLint's configuration and ignores exclude this path. */
  isIgnored(path: string): boolean | Promise<boolean>;
  /** The extensions this guard resolves (`ts`, `tsx`, `mts`, `cts`). */
  sourceFile: RegExp;
  /** Directories ESLint always ignores, pruned without a call. */
  skip?: ReadonlySet<string>;
}

export class SymlinkError extends Error {
  path: string;

  constructor(path: string) {
    super(`symlink ${path}`);
    this.name = "SymlinkError";
    this.path = path;
  }
}

export function comparePaths(left: string, right: string): number {
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

/** Byte-order sort; the reader's order never reaches the report. */
export function sortPaths(paths: string[]): string[] {
  return [...paths].sort(comparePaths);
}

/**
 * Every source file under the root, in byte order. A symlink is refused
 * instead of followed, so a real path cannot hide behind one; `.git` and
 * `node_modules` are pruned because ESLint always ignores them.
 */
export async function discoverSourceFiles(options: DiscoveryOptions): Promise<string[]> {
  const skip = options.skip ?? new Set([".git", "node_modules"]);
  const files: string[] = [];

  const walk = async (directory: string): Promise<void> => {
    for (const entry of options.readdir(directory)) {
      if (skip.has(entry.name)) continue;
      const path = join(directory, entry.name);
      if (entry.isSymbolicLink()) throw new SymlinkError(path);
      if (entry.isDirectory()) {
        await walk(path);
      } else if (options.sourceFile.test(entry.name) && !(await options.isIgnored(path))) {
        files.push(path);
      }
    }
  };

  await walk(options.root);
  return sortPaths(files);
}
