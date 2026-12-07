// Discovery for `check_config.mjs`: the set of TypeScript files is whatever
// ESLint's own configuration and ignore decisions accept, never a list of
// directory names that drifts from `eslint .` (#1177, #2040). The walk and the
// sort are functions of injected readers, so their set and their order are
// unit-tested without depending on the host's readdir order (#1164, #2041).
//
// A directory is entered only when ESLint would lint something in it, so a
// symlink or unreadable directory ESLint ignores (tmp/, vendor/, public/)
// cannot block lint (#2053). A symlink in a linted directory is still refused.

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
  /** True when ESLint would lint at least one source file in this directory. */
  linted(directory: string): boolean | Promise<boolean>;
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

export class ReadError extends Error {
  path: string;

  constructor(path: string, cause: unknown) {
    super(cause instanceof Error ? cause.message : String(cause));
    this.name = "ReadError";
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

/** Every linted source file under the root, in byte order. */
export async function discoverSourceFiles(options: DiscoveryOptions): Promise<string[]> {
  const skip = options.skip ?? new Set([".git", "node_modules"]);
  const files: string[] = [];

  const walk = async (directory: string): Promise<void> => {
    let entries: DirectoryEntry[];
    try {
      entries = options.readdir(directory);
    } catch (error) {
      throw new ReadError(directory, error);
    }
    for (const entry of entries) {
      if (skip.has(entry.name)) continue;
      const path = join(directory, entry.name);
      if (entry.isDirectory() || entry.isSymbolicLink()) {
        if (!(await options.linted(path))) continue;
        if (entry.isSymbolicLink()) throw new SymlinkError(path);
        await walk(path);
      } else if (options.sourceFile.test(entry.name) && !(await options.isIgnored(path))) {
        files.push(path);
      }
    }
  };

  await walk(options.root);
  return sortPaths(files);
}
