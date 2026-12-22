// Discovery for `check_config.mjs`: the set of TypeScript files is whatever
// ESLint's own configuration and ignore decisions accept, never a list of
// directory names that drifts from `eslint .` (#1177, #2040). The walk and the
// sort are functions of injected readers, so their set and their order are
// unit-tested without depending on the host's readdir order (#1164, #2041).
//
// Every readable directory is entered and each file is filtered by ESLint's
// own ignore decision, so a name-scoped `files` config (for example
// `**/*.config.ts`) is covered exactly. The probe runs only for symlinks and
// unreadable directories, where the contents cannot be listed: a symlink or
// unreadable directory ESLint ignores (tmp/, vendor/, public/) is skipped
// without being read (#2053, #2058). A symlink in a linted directory is
// refused.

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
  /**
   * True when ESLint would lint at least one source file in this directory.
   * Used only for symlinks and unreadable directories (#2058).
   */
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

  const walk = async (directory: string, root: boolean): Promise<void> => {
    let entries: DirectoryEntry[];
    try {
      entries = options.readdir(directory);
    } catch (error) {
      // A readable directory needs no probe: the entries are filtered one by
      // one below. When the read fails, ESLint's decision decides whether the
      // unreadable directory is ignored (skip) or must be reported (#2053).
      if (!root && !(await options.linted(directory))) return;
      throw new ReadError(directory, error);
    }
    for (const entry of entries) {
      if (skip.has(entry.name)) continue;
      const path = join(directory, entry.name);
      if (entry.isSymbolicLink()) {
        if (options.sourceFile.test(entry.name)) {
          // A source-file symlink is refused when ESLint would lint that
          // name, including under a name-scoped files config (#2058).
          if (!(await options.isIgnored(path))) throw new SymlinkError(path);
          continue;
        }
        // A directory or non-source symlink has no readable listing here;
        // the probe decides whether ESLint would lint it at all.
        if (await options.linted(path)) throw new SymlinkError(path);
        continue;
      }
      if (entry.isDirectory()) {
        await walk(path, false);
      } else if (options.sourceFile.test(entry.name) && !(await options.isIgnored(path))) {
        files.push(path);
      }
    }
  };

  await walk(options.root, true);
  return sortPaths(files);
}
