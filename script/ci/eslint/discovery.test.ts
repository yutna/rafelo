import { join } from "node:path";
import { describe, expect, it } from "vitest";

import { ReadError, SymlinkError, discoverSourceFiles, sortPaths } from "./discovery.mts";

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
    const tree: Record<string, Entry[]> = {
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
      linted: () => true,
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

  it("enters every readable directory and filters files by ESLint's decision", async () => {
    const seen: string[] = [];
    const tree: Record<string, Entry[]> = {
      [ROOT]: [
        entry(".git", "directory"),
        entry("node_modules", "directory"),
        entry("tmp", "directory"),
        entry("tools", "directory"),
        entry("app", "directory"),
      ],
      [join(ROOT, "tmp")]: [entry("x.ts", "file")],
      [join(ROOT, "tools")]: [entry("vite.config.ts", "file")],
      [join(ROOT, "app")]: [entry("y.ts", "file"), entry("skip.ts", "file")],
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir: reader(tree, seen),
      isIgnored: (path) => [join(ROOT, "tmp", "x.ts"), join(ROOT, "app", "skip.ts")].includes(path),
      // A name-scoped `files` config makes every probe report ignored (or
      // unconfigured); the readable walk must still find vite.config.ts.
      linted: () => false,
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([join(ROOT, "app", "y.ts"), join(ROOT, "tools", "vite.config.ts")]);
    expect(seen).toContain(join(ROOT, "tmp"));
    expect(seen).toContain(join(ROOT, "tools"));
    expect(seen).not.toContain(join(ROOT, ".git"));
    expect(seen).not.toContain(join(ROOT, "node_modules"));
  });

  it("filters a readable nested ignored directory's files while visiting it", async () => {
    const seen: string[] = [];
    const tree: Record<string, Entry[]> = {
      [ROOT]: [entry("app", "directory")],
      [join(ROOT, "app")]: [entry("ignored", "directory"), entry("x.ts", "file")],
      [join(ROOT, "app", "ignored")]: [entry("y.ts", "file")],
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir: reader(tree, seen),
      isIgnored: (path) => path === join(ROOT, "app", "ignored", "y.ts"),
      linted: () => false,
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([join(ROOT, "app", "x.ts")]);
    expect(seen).toContain(join(ROOT, "app", "ignored"));
  });

  it("skips an unreadable ignored nested directory without a read error", async () => {
    const failing = join(ROOT, "app", "ignored");
    const readdir = (directory: string) => {
      if (directory === failing) throw new Error("EACCES: permission denied");
      if (directory === ROOT) {
        return [{ name: "app", isDirectory: () => true, isSymbolicLink: () => false }];
      }
      return [
        { name: "ignored", isDirectory: () => true, isSymbolicLink: () => false },
        { name: "x.ts", isDirectory: () => false, isSymbolicLink: () => false },
      ];
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir,
      isIgnored: () => false,
      linted: (directory) => directory !== failing,
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([join(ROOT, "app", "x.ts")]);
  });

  it("reports an unreadable root even when nothing under it would be linted", async () => {
    const readdir = () => {
      throw new Error("EACCES: permission denied");
    };

    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir,
        isIgnored: () => false,
        linted: () => false,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toMatchObject({ name: "ReadError", path: ROOT });
  });

  it("skips an unreadable directory ESLint does not lint", async () => {
    const failing = join(ROOT, "tmp");
    const readdir = (directory: string) => {
      if (directory === failing) throw new Error("EACCES: permission denied");
      return [
        { name: "tmp", isDirectory: () => true, isSymbolicLink: () => false },
        { name: "app.ts", isDirectory: () => false, isSymbolicLink: () => false },
      ];
    };

    const files = await discoverSourceFiles({
      root: ROOT,
      readdir,
      isIgnored: () => false,
      linted: (directory) => directory !== failing,
      sourceFile: SOURCE_FILE,
    });

    expect(files).toEqual([join(ROOT, "app.ts")]);
  });

  it("refuses a source-file symlink under a name-scoped files config", async () => {
    const linked = join(ROOT, "tools", "vite.config.ts");
    const tree: Record<string, Entry[]> = {
      [ROOT]: [entry("tools", "directory")],
      [join(ROOT, "tools")]: [entry("vite.config.ts", "symlink")],
    };
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree),
        isIgnored: (path) => !path.endsWith(".config.ts"),
        linted: () => false,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toMatchObject({ name: "SymlinkError", path: linked });
  });

  it("skips a symlink in an ignored directory but refuses one that is linted", async () => {
    const tree: Record<string, Entry[]> = {
      [ROOT]: [entry("tmp", "symlink")],
    };
    const seenIgnored: string[] = [];
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree, seenIgnored),
        isIgnored: () => false,
        linted: () => false,
        sourceFile: SOURCE_FILE,
      }),
    ).resolves.toEqual([]);
    expect(seenIgnored).toEqual([ROOT]);

    const linked = join(ROOT, "app", "linked.ts");
    tree[ROOT] = [entry("app", "directory")];
    tree[join(ROOT, "app")] = [entry("linked.ts", "symlink")];
    const seenLinked: string[] = [];
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree, seenLinked),
        isIgnored: () => false,
        linted: () => true,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toMatchObject({ name: "SymlinkError", path: linked });
    expect(seenLinked).not.toContain(linked);
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir: reader(tree),
        isIgnored: () => false,
        linted: () => true,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toBeInstanceOf(SymlinkError);
  });

  it("names the directory it could not read", async () => {
    const failing = join(ROOT, "app");
    const readdir = (directory: string) => {
      if (directory === failing) throw new Error("EACCES: permission denied");
      return [{ name: "app", isDirectory: () => true, isSymbolicLink: () => false }];
    };

    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir,
        isIgnored: () => false,
        linted: () => true,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toMatchObject({
      name: "ReadError",
      path: failing,
      message: "EACCES: permission denied",
    });
    await expect(
      discoverSourceFiles({
        root: ROOT,
        readdir,
        isIgnored: () => false,
        linted: () => true,
        sourceFile: SOURCE_FILE,
      }),
    ).rejects.toBeInstanceOf(ReadError);
  });
});
