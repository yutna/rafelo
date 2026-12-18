// TS-07: count exported names for the ARCH-12 growth budgets through the
// TypeScript compiler API, not by counting source lines. Input is JSON on
// stdin: [{ key, label, root, files }]. Output is JSON:
// { counts: { key: number }, errors: [string] }.
import path from "node:path";
import ts from "typescript";

let input = "";
for await (const chunk of process.stdin) input += chunk;

const surfaces = JSON.parse(input);
const program = ts.createProgram(
  surfaces.flatMap((surface) => surface.files),
  {
    target: ts.ScriptTarget.ES2022,
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    jsx: ts.JsxEmit.ReactJSX,
    skipLibCheck: true,
    allowImportingTsExtensions: true,
    noEmit: true,
  },
);
const checker = program.getTypeChecker();
const result = { counts: {}, errors: [] };

for (const surface of surfaces) {
  let count = 0;
  for (const file of surface.files) {
    const source = program.getSourceFile(path.resolve(file));
    if (!source) {
      result.errors.push(`${surface.label}: cannot read ${path.relative(surface.root, file)}`);
      continue;
    }
    let hiddenReexport = false;
    ts.forEachChild(source, (node) => {
      if (!ts.isExportDeclaration(node) || !node.moduleSpecifier) return;
      const clause = node.exportClause;
      if (clause && !ts.isNamespaceExport(clause)) return;
      hiddenReexport = true;
      const form = clause ? `export * as ${clause.name.text}` : "export *";
      result.errors.push(
        `${surface.label}: ${form} is not allowed in ${path.relative(surface.root, file)}`,
      );
    });
    if (hiddenReexport) continue;

    const symbol = checker.getSymbolAtLocation(source);
    const exports = symbol ? checker.getExportsOfModule(symbol) : [];
    count += exports.length;
  }
  result.counts[surface.key] = count;
}

process.stdout.write(JSON.stringify(result));
