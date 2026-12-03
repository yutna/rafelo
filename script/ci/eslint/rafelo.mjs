// Local ESLint rules (TS-05). The TS-07 meta-check lists these names and
// requires a canary for each. The skip forms are one list shared with the Ruby
// scanner (script/ci/skips); script/ci/skip_forms_canary runs every form's
// sample through both checks.
import { readFileSync } from "node:fs";

const SKIP_FORMS = JSON.parse(
  readFileSync(new URL("../skip_forms.json", import.meta.url), "utf8"),
).forms.map((form) => new RegExp(form.source, form.flags ?? ""));
const ISSUE_REFERENCE = /(?:#\d+|https:\/\/github\.com\/[^/\s]+\/[^/\s]+\/issues\/\d+)/;

// A form only counts in code, and only a comment can carry the issue
// reference: a "#123" inside a test title is not an issue link (TS-04). The
// tokens are ESLint's own, so prose in strings, JSX text, templates, regexes
// and comments never reads as a skip (#1522).
const MASKED_TOKEN_TYPES = new Set(["String", "Template", "JSXText", "RegularExpression"]);

const mask = (text, ranges) => {
  const characters = text.split("");
  for (const { range } of ranges) {
    for (let index = range[0]; index < range[1]; index += 1) {
      if (characters[index] !== "\n" && characters[index] !== "\r") characters[index] = " ";
    }
  }
  return characters.join("");
};

const skipNeedsIssue = {
  meta: {
    type: "problem",
    docs: { description: "A skipped test carries an issue reference on its line (TS-05)." },
    schema: [],
    messages: {
      missing:
        "A skip needs an issue reference (#<number> or an issue URL) on the same line (TS-05).",
    },
  },
  create(context) {
    return {
      Program() {
        const source = context.sourceCode ?? context.getSourceCode();
        const tokens = (source.ast.tokens ?? []).filter((token) =>
          MASKED_TOKEN_TYPES.has(token.type),
        );
        const comments = source.ast.comments ?? [];
        const code = mask(source.text, [...tokens, ...comments]).split("\n");
        const seen = mask(source.text, tokens).split("\n");

        code.forEach((line, index) => {
          if (line.trim() === "") return;
          if (!SKIP_FORMS.some((form) => form.test(line))) return;
          if (ISSUE_REFERENCE.test(seen[index] ?? "")) return;
          context.report({
            loc: { line: index + 1, column: 0 },
            messageId: "missing",
          });
        });
      },
    };
  },
};

// FE-18 and ARCH-10: TypeScript never builds a URL; Rails sends every href in
// the page props. One evaluator over the AST decides what a string expression
// is worth statically: a literal, a template without expressions, a TypeScript
// cast, a concatenation of static parts, the leading quasi of a template, and
// the alternatives of a conditional or logical expression. The rule reports
//
//  - a fetch argument, a `new URL` first argument, or a JSX href/src/action
//    whose static value is an app path ("/...") or an absolute/scheme URL,
//    except the exact bare /core/client_errors fetch;
//  - a `new URL` base with an absolute origin (a scheme or "//");
//  - any other template or concatenation whose leading text is a fixed URL,
//    which is the form 05_frontend.md names.
//
// The static boundary, recorded in lessons-learned: a fixed URL held in a
// variable and read later (`const d = "/orders"; fetch(d)`), a URL assembled by
// a function, and a server-provided href stay legal (#1490, #1500).
const URL_MESSAGE = "Do not build URLs in TypeScript; use the href Rails sends in props (ARCH-10).";
const BASE_MESSAGE =
  "Do not give new URL an absolute base; use a same-origin path or a module URL (ARCH-10).";
const KERNEL_ERROR_PATH = "/core/client_errors";
const FIXED_URL = /^(?:\/|(?:https?|data|javascript|blob):)/i;
const EXTERNAL_ORIGIN = /^(?:[a-z][a-z0-9+.-]*:|\/\/)/i;
const URL_ATTRIBUTES = new Set(["href", "src", "action", "formAction", "poster"]);
const WRAPPERS = new Set([
  "TSAsExpression",
  "TSSatisfiesExpression",
  "TSNonNullExpression",
  "TSTypeAssertion",
  "ChainExpression",
  "ParenthesizedExpression",
]);
const DYNAMIC = { text: "", open: true };

const quasiText = (quasi) => quasi.value.cooked ?? quasi.value.raw;

const dedupe = (candidates) => {
  const seen = new Set();
  return candidates.filter((candidate) => {
    const key = `${candidate.open}\u0000${candidate.text}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
};

// Combine the static parts of a concatenation. An open left side already
// fixed the leading text; an open right side leaves the text it followed.
const concatenate = (left, right) =>
  dedupe(
    left.flatMap((first) =>
      first.open
        ? [first]
        : right.map((second) => ({
            text: first.text + second.text,
            open: second.open,
          })),
    ),
  );

// The static value of an expression: a list of `{ text, open }`, where `text`
// is the whole value when `open` is false and its leading part when it is
// true. A conditional or logical expression yields one entry per alternative.
const evaluate = (node) => {
  if (!node) return [DYNAMIC];

  switch (node.type) {
    case "Literal":
      return typeof node.value === "string" ? [{ text: node.value, open: false }] : [DYNAMIC];
    case "TemplateLiteral": {
      const leading = quasiText(node.quasis[0]);
      if (node.expressions.length === 0) return [{ text: leading, open: false }];
      const parts = node.expressions.map(evaluate);
      if (parts.every((part) => part.length === 1 && !part[0].open)) {
        const text = parts.reduce(
          (value, part, index) => value + part[0].text + quasiText(node.quasis[index + 1]),
          leading,
        );
        return [{ text, open: false }];
      }
      return [{ text: leading, open: true }];
    }
    case "BinaryExpression":
      return node.operator === "+"
        ? concatenate(evaluate(node.left), evaluate(node.right))
        : [DYNAMIC];
    case "ConditionalExpression":
      return dedupe([...evaluate(node.consequent), ...evaluate(node.alternate)]);
    case "LogicalExpression":
      return dedupe([...evaluate(node.left), ...evaluate(node.right)]);
    case "SequenceExpression":
      return evaluate(node.expressions[node.expressions.length - 1]);
    case "NewExpression":
      return calleeName(node.callee) === "Request" ? evaluate(node.arguments[0]) : [DYNAMIC];
    default:
      return WRAPPERS.has(node.type) ? evaluate(node.expression) : [DYNAMIC];
  }
};

const memberName = (member) => {
  if (!member || member.type !== "MemberExpression") return null;
  if (!member.computed && member.property.type === "Identifier") return member.property.name;
  if (member.computed && member.property.type === "Literal") return String(member.property.value);
  return null;
};

const calleeName = (callee) => {
  if (!callee) return null;
  if (callee.type === "Identifier") return callee.name;
  return memberName(callee);
};

const isFixedUrl = (candidate) => FIXED_URL.test(candidate.text);

// An app path or an absolute URL in a fetch argument, a `new URL` first
// argument, or a JSX URL attribute. The kernel's own error endpoint is the one
// fixed URL browser code may name.
const checkArgument = (context, node, { allowKernel = false } = {}) => {
  if (!node) return;
  const fixed = evaluate(node).some(
    (candidate) =>
      isFixedUrl(candidate) &&
      !(allowKernel && !candidate.open && candidate.text === KERNEL_ERROR_PATH),
  );
  if (fixed) context.report({ node, messageId: "built" });
};

const isUrlAttribute = (attribute) =>
  attribute.name.type === "JSXIdentifier" && URL_ATTRIBUTES.has(attribute.name.name);

const attributeValue = (attribute) => {
  if (!attribute.value) return null;
  if (attribute.value.type === "Literal") return attribute.value;
  if (attribute.value.type === "JSXExpressionContainer") return attribute.value.expression;
  return null;
};

// True when the node sits inside a fetch argument, a `new URL` argument, or a
// URL attribute value: the argument checks report it there, once.
const inUrlContext = (node) => {
  for (let current = node.parent; current; current = current.parent) {
    if (current.type === "CallExpression" && calleeName(current.callee) === "fetch") return true;
    if (current.type === "NewExpression" && calleeName(current.callee) === "URL") return true;
    if (current.type === "JSXAttribute") return isUrlAttribute(current);
  }
  return false;
};

// The left operand of a concatenation is part of the outer leading text; the
// outer node reports it once.
const isLeftOfConcat = (node) => {
  let child = node;
  let parent = node.parent;
  while (parent && WRAPPERS.has(parent.type)) {
    child = parent;
    parent = parent.parent;
  }
  return parent?.type === "BinaryExpression" && parent.operator === "+" && parent.left === child;
};

const noBuiltUrl = {
  meta: {
    type: "problem",
    docs: {
      description: "TypeScript builds no URL; Rails sends the href in props (ARCH-10, FE-18).",
    },
    schema: [],
    messages: { built: URL_MESSAGE, base: BASE_MESSAGE },
  },
  create(context) {
    return {
      CallExpression(node) {
        if (calleeName(node.callee) === "fetch") {
          checkArgument(context, node.arguments[0], { allowKernel: true });
        }
      },
      NewExpression(node) {
        if (calleeName(node.callee) !== "URL") return;
        checkArgument(context, node.arguments[0]);
        const base = node.arguments[1];
        if (base && evaluate(base).some((candidate) => EXTERNAL_ORIGIN.test(candidate.text))) {
          context.report({ node: base, messageId: "base" });
        }
      },
      JSXAttribute(node) {
        if (isUrlAttribute(node)) checkArgument(context, attributeValue(node));
      },
      TemplateLiteral(node) {
        if (inUrlContext(node) || isLeftOfConcat(node)) return;
        checkArgument(context, node);
      },
      BinaryExpression(node) {
        if (node.operator !== "+") return;
        if (inUrlContext(node) || isLeftOfConcat(node)) return;
        checkArgument(context, node);
      },
    };
  },
};

const ROLE_QUERY_NAME = /^(?:get|query|find)(?:All)?ByRole$/;
const HOISTED_ROLE_MESSAGE =
  "Take the accessible name from the i18n helper, not a literal or another helper (TS-04).";

const asLiteralName = (node) => {
  if (!node) return false;
  if (node.type === "Literal")
    return typeof node.value === "string" || typeof node.value === "number";
  return node.type === "TemplateLiteral" && node.expressions.length === 0;
};

const roleQuery = (node) => {
  if (node.type !== "CallExpression") return false;
  if (node.callee.type === "Identifier") return ROLE_QUERY_NAME.test(node.callee.name);
  return ROLE_QUERY_NAME.test(memberName(node.callee) ?? "");
};

const directNameValue = (options) => {
  if (!options || options.type !== "ObjectExpression") return null;
  for (const property of options.properties) {
    if (property.type !== "Property") continue;
    const key = property.key;
    const name =
      key.type === "Identifier"
        ? key.name
        : key.type === "Literal" && typeof key.value === "string"
          ? key.value
          : null;
    if (name === "name") return property.value;
  }
  return null;
};

// TS-04: a literal that reaches the query through a local binding is the same
// hard-coded copy as a literal in the options object, and a call must be the
// shared i18n helper. The rule resolves the identifier in its own lexical
// scope, so a parameter does not inherit a same-named literal elsewhere.
const WRAPPER_TYPES = new Set([
  "TSAsExpression",
  "TSSatisfiesExpression",
  "TSNonNullExpression",
  "TSTypeAssertion",
  "ChainExpression",
  "ParenthesizedExpression",
]);

const unwrapRoleExpression = (node) => {
  let current = node;
  while (current && WRAPPER_TYPES.has(current.type)) current = current.expression;
  return current;
};

const noHoistedRoleName = {
  meta: {
    type: "problem",
    docs: {
      description: "A role query takes its accessible name from the i18n helper (TS-04).",
    },
    schema: [],
    messages: { hoisted: HOISTED_ROLE_MESSAGE },
  },
  create(context) {
    const sourceCode = context.sourceCode ?? context.getSourceCode();
    const findVariable = (node, name) => {
      for (let scope = sourceCode.getScope(node); scope; scope = scope.upper) {
        const variable = scope.variables.find((candidate) => candidate.name === name);
        if (variable) return variable;
      }
      return null;
    };
    const knownImport = (variable) =>
      variable.defs.some((definition) => {
        if (definition.type !== "ImportBinding") return false;
        const imported = definition.node?.imported?.name;
        const module = definition.parent?.source?.value;
        return (
          imported === "i18nName" || (typeof module === "string" && /(^|\/)test_i18n$/.test(module))
        );
      });
    const i18nNameCall = (node) => {
      if (!node || node.type !== "CallExpression") return false;
      const callee = unwrapRoleExpression(node.callee);
      if (callee.type === "Identifier") {
        if (callee.name === "i18nName") return true;
        const variable = findVariable(callee, callee.name);
        return Boolean(variable && knownImport(variable));
      }
      return memberName(callee) === "i18nName";
    };
    const verdict = (node, seen) => {
      const value = unwrapRoleExpression(node);
      if (!value) return "allowed";
      if (asLiteralName(value)) return "literal";
      if (value.type === "CallExpression") return i18nNameCall(value) ? "allowed" : "disallowed";
      if (value.type !== "Identifier") return "allowed";
      const variable = findVariable(value, value.name);
      if (!variable || seen.has(variable)) return "allowed";
      seen.add(variable);
      const definitions = variable.defs.filter(
        (definition) => definition.type === "Variable" && definition.node?.init,
      );
      if (definitions.length === 0) return "allowed";
      const verdicts = definitions.map((definition) => verdict(definition.node.init, seen));
      if (verdicts.includes("literal")) return "literal";
      return verdicts.includes("disallowed") ? "disallowed" : "allowed";
    };
    return {
      CallExpression(node) {
        if (!roleQuery(node)) return;
        const value = unwrapRoleExpression(directNameValue(node.arguments[1]));
        if (!value) return;
        // The no-restricted-syntax selector reports a direct literal; this
        // rule owns the indirect paths and the non-i18n call.
        if (value.type === "Literal") return;
        if (verdict(value, new Set()) !== "allowed") {
          context.report({ node: value, messageId: "hoisted" });
        }
      },
    };
  },
};

export default {
  meta: { name: "rafelo" },
  rules: {
    "skip-needs-issue": skipNeedsIssue,
    "no-built-url": noBuiltUrl,
    "no-hoisted-role-name": noHoistedRoleName,
  },
};
