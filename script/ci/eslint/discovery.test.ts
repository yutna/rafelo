import { join } from "node:path";
import { describe, expect, it } from "vitest";

import { SymlinkError, discoverSourceFiles, sortPaths } from "./discovery.mts";

const SOURCE_FILE = /\.(?:ts|tsx|mts|cts)$/;
const ROOT = join("/", "r");

type Entry = { name: string; kind: "file" | "directory" | "symlink" };

function entry(name: string, kind: Entry["kind"]): Entry {
  return { name, kind };
}

function reader(tree: Record<string, Entry[]>, seen: string[] = []) {
  return (directory: string) => {
    seen.push(directory);
    return (tree[directory] ?? []).map((item) => ({
      name: item.name,
      isDirectory: () => item.kind === "directory",
      isSymbolicLink: () => item.kind === "symlink",
    }));
  };
}

describe("check_config discovery", () => {
  it("sorts paths in byte order whatever order the reader returns", () => {
    expect(sortPaths([join(ROOT, "b.ts"), join(ROOT, "a.ts"), join(ROOT, "c", "a.ts")])).toEqual([
      join(ROOT, "a.ts"),
      join(ROOT, "b.ts"),
      join(ROOT, "c", "a.ts"),
    ]);
  });

  it("walks nested and new top-level directories and returns source files sorted", async () => {
    const seen: string[] = [];
    const tree = {
      [ROOT]: [
        entry("zzz", "directory"),
        entry("stories", "directory"),
        entry("README.md", "file"),
      ],
      [join(ROOT, "stories")]: [entry("public", "directory"), entry("story.tsx", "file")],
      [join(ROOT, "stories", "public")]: [entry("card.mts", "file")],
      [join(ROOT, "zzz")]: [entry("last.cts", "file")],
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir: reader(tree, seen),
      isIgnored: () => false,
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([
      join(ROOT, "stories", "public", "card.mts"),
      join(ROOT, "stories", "story.tsx"),
      join(ROOT, "zzz", "last.cts"),
    ]);
    expect(seen).toEqual([
      ROOT,
      join(ROOT, "zzz"),
      join(ROOT, "stories"),
      join(ROOT, "stories", "public"),
    ]);
  });

  it("keeps only what ESLint accepts and never visits .git or node_modules", async () => {
    const seen: string[] = [];
    const tree = {
      [ROOT]: [
        entry(".git", "directory"),
        entry("node_modules", "directory"),
        entry("tmp", "directory"),
        entry("app", "directory"),
      ],
      [join(ROOT, "tmp")]: [entry("x.ts", "file")],
      [join(ROOT, "app")]: [entry("y.ts", "file")],
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir: reader(tree, seen),
      isIgnored: (path) => Promise.resolve(path === join(ROOT, "tmp", "x.ts")),
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([join(ROOT, "app", "y.ts")]);
    expect(seen).not.toContain(join(ROOT, ".git"));
    expect(seen).not.toContain(join(ROOT, "node_modules"));
  });

  it("refuses a symlink and names the path it would have hidden", async () => {
    const linked = join(ROOT, "app", "linked.ts");
    const tree = {
      [ROOT]: [entry("app", "directory")],
      [join(ROOT, "app")]: [entry("linked.ts", "symlink")],
    };

    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree),
        isIgnored: () => false,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toMatchObject({ name: "SymlinkError", path: linked });
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree),
        isIgnored: () => false,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toBeInstanceOf(SymlinkError);
  });
});
