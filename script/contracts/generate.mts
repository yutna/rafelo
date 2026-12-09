import { existsSync, globSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { z } from "zod";

import { sharedPropsSchema } from "@core/contracts/page_props.schema";

const rootArg = process.argv.indexOf("--root");
const root = rootArg >= 0 ? resolve(process.argv[rootArg + 1]) : process.cwd();
const check = process.argv.includes("--check");
if (!existsSync(root)) {
  console.error(`contracts: root does not exist: ${root}`);
  process.exit(1);
}
const sharedUri = "https://rafelo.local/contracts/_shared.json";
const pageKeys = ["data", "meta", "query", "pagination", "can"];
const sharedKeys = Object.keys(sharedPropsSchema.shape);
const expectedKeys = [...sharedKeys, ...pageKeys].sort();

function fail(message: string): never {
  console.error(`contracts: ${message}`);
  process.exit(1);
}

function outputPath(source: string): string {
  if (source.startsWith("app/frontend/pages/")) {
    return resolve(
      root,
      "config/contracts/pages",
      relative("app/frontend/pages", source).replace(/\.schema\.ts$/, ".json"),
    );
  }
  const match = source.match(/^engines\/([^/]+)\/app\/frontend\/pages\//);
  if (match) {
    return resolve(
      root,
      "engines",
      match[1],
      "config/contracts/pages",
      relative(`engines/${match[1]}/app/frontend/pages`, source).replace(/\.schema\.ts$/, ".json"),
    );
  }
  const dummy = source.match(/^engines\/([^/]+)\/spec\/dummy_engine\/app\/frontend\/pages\//);
  if (dummy) {
    return resolve(
      root,
      "engines",
      dummy[1],
      "spec/dummy_engine/config/contracts/pages",
      relative(`engines/${dummy[1]}/spec/dummy_engine/app/frontend/pages`, source).replace(
        /\.schema\.ts$/,
        ".json",
      ),
    );
  }
  fail(`unexpected page schema path ${source}`);
}

function isStringIdType(property: Record<string, unknown>): boolean {
  return property.type === "string";
}

// CT-02: a *Id reference may be absent, and an absent value is `null`, so a
// nullable string is valid. Zod emits `type: ["string", "null"]`; an anyOf or
// oneOf with exactly the string and null members is the other accepted shape.
function isNullableStringIdType(property: Record<string, unknown>): boolean {
  if (isStringIdType(property)) return true;

  const type = property.type;
  if (Array.isArray(type)) {
    return type.length === 2 && type.includes("string") && type.includes("null");
  }

  for (const key of ["anyOf", "oneOf"]) {
    const members = property[key];
    if (!Array.isArray(members) || members.length !== 2) continue;

    const types = members.map((member) =>
      member && typeof member === "object" ? (member as Record<string, unknown>).type : undefined,
    );
    if (types.includes("string") && types.includes("null")) return true;
  }

  return false;
}

function checkStringIds(value: unknown, path: string) {
  if (!value || typeof value !== "object") return;
  const node = value as Record<string, unknown>;
  const properties = node.properties as Record<string, unknown> | undefined;
  if (properties) {
    for (const [key, raw] of Object.entries(properties)) {
      const property = raw && typeof raw === "object" ? (raw as Record<string, unknown>) : {};
      if (key === "id" && !isStringIdType(property)) {
        fail(`${path}.${key} must be a string`);
      }
      if (key.endsWith("Id") && !isNullableStringIdType(property)) {
        fail(`${path}.${key} must be a string`);
      }
      checkStringIds(raw, `${path}.${key}`);
    }
  }
  for (const key of ["items", "anyOf", "oneOf", "allOf", "additionalProperties"]) {
    const child = node[key];
    if (Array.isArray(child))
      child.forEach((entry, index) => checkStringIds(entry, `${path}.${key}[${index}]`));
    else checkStringIds(child, `${path}.${key}`);
  }
}

function writeGenerated(path: string, value: unknown) {
  const content = `${JSON.stringify(value, null, 2)}\n`;
  if (check) {
    let current = "";
    try {
      current = readFileSync(path, "utf8");
    } catch {
      fail(`${relative(root, path)} is missing`);
    }
    if (current !== content) {
      fail(`${relative(root, path)} is stale`);
    }
    return;
  }
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
}

const shared = z.toJSONSchema(sharedPropsSchema, { io: "output", target: "draft-2020-12" });
shared.$id = sharedUri;
checkStringIds(shared, "_shared");
writeGenerated(resolve(root, "config/contracts/_shared.json"), shared);

const sources = [
  ...globSync("app/frontend/pages/**/*.schema.ts", { cwd: root }),
  ...globSync("engines/*/app/frontend/pages/**/*.schema.ts", { cwd: root }),
  ...globSync("engines/*/spec/dummy_engine/app/frontend/pages/**/*.schema.ts", { cwd: root }),
].sort();

if (sources.length === 0) {
  fail("no page schemas found");
}

for (const source of sources) {
  const module = await import(pathToFileURL(resolve(root, source)).href);
  const pageSchema = module.pageSchema;
  if (!pageSchema) {
    fail(`${source} does not export pageSchema`);
  }
  const schema = z.toJSONSchema(pageSchema, { io: "output", target: "draft-2020-12" }) as Record<
    string,
    unknown
  >;
  checkStringIds(schema, source);
  const properties = (schema.properties ?? {}) as Record<string, unknown>;
  schema.properties = properties;
  const keys = Object.keys(properties).sort();
  if (JSON.stringify(keys) !== JSON.stringify(expectedKeys)) {
    fail(`${source} does not use definePage (keys ${keys.join(", ")})`);
  }
  for (const key of sharedKeys) {
    properties[key] = { $ref: `${sharedUri}#/properties/${key}` };
  }
  writeGenerated(outputPath(source), schema);
}

const expectedOutputs = new Set(sources.map((source) => outputPath(source)));
for (const pattern of [
  "config/contracts/pages/**/*.json",
  "engines/*/config/contracts/pages/**/*.json",
]) {
  for (const path of globSync(pattern, { cwd: root })) {
    const full = resolve(root, path);
    if (!expectedOutputs.has(full)) fail(`${path} has no page schema`);
  }
}

console.log(`contracts: ${check ? "checked" : "generated"} ${sources.length} page schema(s)`);
