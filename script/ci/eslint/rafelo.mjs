// Local ESLint rules (TS-05). The TS-07 meta-check lists these names and
// requires a canary for each. The skip forms are one list shared with the Ruby
// scanner (script/ci/skips); script/ci/skip_forms_canary runs every form's
// sample through both checks.
import { readFileSync } from "node:fs";

import ts from "typescript";

// FE-04: the React state hooks the two wrappers own. eslint.config.mjs imports
// the list for the import ban, so the import rule and the member rule cannot
// drift.
export const STATE_HOOKS = ["useState", "useReducer", "useActionState", "useOptimistic"];
export const STATE_HOOKS_MESSAGE = "Use useDomainReducer or useUiState from @core/lib (FE-04).";

// FE-08: the design-system libraries (and any subpath) are restricted outside
// engines/design_system. eslint.config.mjs uses this list for the static
// no-restricted-imports group and the dynamic ImportExpression rule below, so
// the two cannot drift (#2077).
export const DESIGN_SYSTEM_LIBRARIES = [
  "react-aria-components",
  "@internationalized/date",
  "tailwind-variants",
  "tailwind-merge",
  "echarts",
  "@tanstack/react-table",
  "@tanstack/table-core",
];
export const DESIGN_SYSTEM_LIBRARIES_MESSAGE =
  "Use the @design_system/ component, wrapper, or formatter (FE-07, FE-08, FE-20).";

export const ENGINES_IMPORT_MESSAGE =
  "Only the page resolver uses @engines/; use @core/, @design_system/, or @<engine>/public/ (ARCH-10).";
const DANGEROUS_HTML_MESSAGE =
  "Do not use dangerouslySetInnerHTML; render content through React (FE-18).";

const escapeRegExp = (value) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&").replaceAll("/", "\\/");
const DESIGN_SYSTEM_LIBRARY_PATTERN = `(?:${DESIGN_SYSTEM_LIBRARIES.map(escapeRegExp).join("|")})(?:\\/.*)?`;
const DESIGN_SYSTEM_IMPORT_SELECTOR =
  `ImportExpression:matches([source.value=/^${DESIGN_SYSTEM_LIBRARY_PATTERN}$/], ` +
  `[source.type='TemplateLiteral'][source.expressions.length=0]` +
  `[source.quasis.0.value.cooked=/^${DESIGN_SYSTEM_LIBRARY_PATTERN}$/])`;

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
//  - a browser fetch argument (bare, or a window/globalThis/self receiver;
//    a Cache API `cache.fetch` is not browser fetch), a `new URL`, `Request`,
//    `EventSource` or `Worker` first argument, a JSX URL attribute (or
//    `<object data>`), a router/form/window/navigator/history/location
//    navigation target, an `xhr.open` URL, or a `location.href`/
//    `location.pathname` assignment whose static value is an app path
//    ("/...") or an absolute URL (any scheme: http, https, mailto, tel,
//    data, javascript, ...), except the exact bare /core/client_errors fetch;
//  - a `new URL` base with an absolute origin (a scheme or "//");
//  - any other template or concatenation whose leading text is URL-shaped (an
//    app path, a scheme followed by "//", or mailto/tel/sms/geo/urn/data/
//    javascript/blob), which is the form 05_frontend.md names. Prose such as
//    `app:${name}` or `docs:canary: ${name}` is not a URL.
//
// FE-18 names the one reason a URL-shaped value is legal: every use of it
// renders text, in one of six forms. `consumption` below is that model: a JSX
// child, a non-URL attribute of an intrinsic element, an argument or result of
// a String method, an argument of the `t` helper, a `.map`/`.flatMap` result,
// or a variable binding whose every read use is one of these. The receiver and
// type source is the project's TypeScript checker (the parser's projectService
// program), so imported types, nullable members and inferred callback
// parameters resolve; the same-file index below is the fallback when a file
// has no program, and a value it cannot see reports (#2149, #2136, #2129;
// owner reading in #2062). The Cache API exemption is the DOM's own `Cache`
// type only: an app's imported, global or shadowed type of that name stays a
// URL sink. A variable exported or used in a URL context still reports, and
// every URL sink stays reported.
//
// The static boundary, recorded in lessons-learned: a fixed URL held in a
// variable and read later (`const d = "/orders"; fetch(d)`), a URL assembled by
// a function, and a server-provided href stay legal (#1490, #1500).
const URL_MESSAGE = "Do not build URLs in TypeScript; use the href Rails sends in props (ARCH-10).";
const BASE_MESSAGE =
  "Do not give new URL an absolute base; use a same-origin path or a module URL (ARCH-10).";
const KERNEL_ERROR_PATH = "/core/client_errors";
const FIXED_URL = /^(?:\/|[a-z][a-z0-9+.-]*:)/i;
// A bare template or concatenation is reported only when its leading text is
// URL-shaped: an app path, a hierarchical scheme, or a known non-hierarchical
// scheme. Without this split, `docs:canary: ${name}` reads as a `docs:` URL.
const LEADING_URL = /^(?:\/|[a-z][a-z0-9+.-]*:\/\/)/i;
const LEADING_SCHEME = /^(?:mailto|tel|sms|geo|urn|data|javascript|blob):/i;
const EXTERNAL_ORIGIN = /^(?:[a-z][a-z0-9+.-]*:|\/\/)/i;
const URL_ATTRIBUTES = new Set([
  "action",
  "formAction",
  "href",
  "poster",
  "src",
  "srcSet",
  "xlinkHref",
]);
// The URL argument of a navigation helper, by receiver. Inertia's router,
// `window.location`/`document.location` (receiver `location`), `window.history`
// (receiver `history`) and the browser objects. `history.pushState`/
// `replaceState` take the URL third (#2070). A `form`-named object keeps a
// conservative row, and a `useForm` result is resolved through the binding
// that created it so aliases and destructured helpers work (#2084).
const NAVIGATION_METHODS = new Map([
  ["router", new Set(["visit", "push", "replace", "get", "post", "put", "patch", "delete"])],
  ["form", new Set(["get", "post", "put", "patch", "delete"])],
  ["window", new Set(["open"])],
  ["location", new Set(["assign", "replace"])],
  ["history", new Set(["pushState", "replaceState"])],
  ["navigator", new Set(["sendBeacon"])],
]);
const FORM_METHODS = new Set(["get", "post", "put", "patch", "delete"]);
const HISTORY_METHODS = new Set(["pushState", "replaceState"]);
// Constructors whose first argument is a URL (#2070).
const URL_CONSTRUCTORS = new Set(["URL", "Request", "EventSource", "Worker", "WebSocket"]);
const HTTP_METHOD = /^(GET|HEAD|POST|PUT|PATCH|DELETE|OPTIONS)$/i;
const LOCATION_PROPERTIES = new Set(["href", "pathname"]);
const LOCATION_HOLDERS = new Set(["document", "globalThis", "self", "window"]);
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
    default:
      return WRAPPERS.has(node.type) ? evaluate(node.expression) : [DYNAMIC];
  }
};

// A static key in either spelling: `x.name`, `x["name"]`, `x[`name`]`, and
// the computed destructuring key `const { [`name`]: local } = x`.
const propertyKeyName = (key) => {
  if (!key) return null;
  if (key.type === "Identifier") return key.name;
  if (key.type === "Literal") return String(key.value);
  if (key.type === "TemplateLiteral" && key.expressions.length === 0) {
    return key.quasis[0].value.cooked ?? null;
  }
  return null;
};

const memberName = (member) => {
  if (!member || member.type !== "MemberExpression") return null;
  if (!member.computed && member.property.type === "Identifier") return member.property.name;
  if (member.computed) return propertyKeyName(member.property);
  return null;
};

const calleeName = (callee) => {
  if (!callee) return null;
  if (callee.type === "Identifier") return callee.name;
  return memberName(callee);
};

const receiverName = (node) => {
  if (!node) return null;
  if (node.type === "Identifier") return node.name;
  return memberName(node);
};

// Browser fetch: the bare call or a window/globalThis/self receiver. A Cache
// API `cache.fetch` reads a same-origin asset, not a URL the app builds
// (#1494).
const FETCH_RECEIVERS = new Set(["window", "globalThis", "self"]);

const isBrowserFetch = (callee) => {
  if (!callee) return false;
  if (callee.type === "Identifier") return callee.name === "fetch";
  return memberName(callee) === "fetch" && FETCH_RECEIVERS.has(receiverName(callee.object));
};

const findVariable = (scope, name) => {
  for (let current = scope; current; current = current.upper) {
    const variable = current.set.get(name);
    if (variable) return variable;
  }
  return null;
};

const isUseFormCall = (node) =>
  node?.type === "CallExpression" && calleeName(node.callee) === "useForm";

// The object Inertia's `useForm` returns, a destructured binding from one, or
// a chained `.transform()` result. Resolved through the binding, so a plain
// `form` parameter or a domain field is not a sink (#2084).
const isFormHelper = (node, context) => {
  if (!node) return false;
  if (isUseFormCall(node)) return true;
  if (node.type === "CallExpression") {
    return (
      node.callee?.type === "MemberExpression" &&
      memberName(node.callee) === "transform" &&
      isFormHelper(node.callee.object, context)
    );
  }
  if (node.type !== "Identifier") return false;
  const sourceCode = context.sourceCode ?? context.getSourceCode();
  const variable = findVariable(sourceCode.getScope(node), node.name);
  const declarator = variable?.defs?.[0]?.node;
  return Boolean(declarator?.type === "VariableDeclarator" && isUseFormCall(declarator.init));
};

const verbArgument = (node) => {
  const method = node.arguments[0];
  if (method?.type !== "Literal" || typeof method.value !== "string") return null;
  return HTTP_METHOD.test(method.value) ? 1 : null;
};

// `form.post(url)`, a destructured `post(url)`, and `form.submit("post", url)`
// on a `useForm` result (#2084).
const formArgument = (node, context) => {
  const callee = node.callee;
  if (!callee || !isFormHelper(callee.type === "Identifier" ? callee : callee.object, context)) {
    return null;
  }
  const method = callee.type === "Identifier" ? callee.name : memberName(callee);
  if (method === "submit") return verbArgument(node);
  return FORM_METHODS.has(method) ? 0 : null;
};

// The argument index of a URL sink call, or null. One table feeds the
// visitor, `inUrlContext` and the canary table (#2070).
const navigationArgument = (node, context) => {
  const form = formArgument(node, context);
  if (form !== null) return form;
  const callee = node?.callee;
  if (!callee || callee.type !== "MemberExpression") return null;
  const methods = NAVIGATION_METHODS.get(receiverName(callee.object));
  const method = memberName(callee);
  if (!methods || !methods.has(method)) return null;
  return HISTORY_METHODS.has(method) ? 2 : 0;
};

// `xhr.open("GET", url)`: any `.open` whose first argument is an HTTP method
// takes its URL second (#2070).
const xhrArgument = (node) => {
  if (memberName(node.callee) !== "open") return null;
  return verbArgument(node);
};

const rootName = (node) => {
  let current = node;
  while (current?.type === "MemberExpression") current = current.object;
  return current?.type === "Identifier" ? current.name : null;
};

const isLocationObject = (node) => {
  if (node?.type === "Identifier") return node.name === "location";
  return (
    node?.type === "MemberExpression" &&
    memberName(node) === "location" &&
    LOCATION_HOLDERS.has(rootName(node.object))
  );
};

// DOM element URL properties share the JSX URL attribute table (#2613).
const ELEMENT_URL_PROPERTIES = new Set(
  [...URL_ATTRIBUTES].map((attribute) => attribute.toLowerCase()),
);

// A DOM element URL property (`link.href`, `img.src`, `form.action`, ...) on
// any receiver except `location`, which has its own navigation entry (#2084).
const elementUrlTarget = (node) => {
  if (node?.type !== "MemberExpression" || locationTarget(node)) return false;
  if (memberName(node.object) === "location") return false;
  const property = memberName(node);
  return property !== null && ELEMENT_URL_PROPERTIES.has(property.toLowerCase());
};

// `x.setAttribute("href", url)`: the second argument is a URL when the name is
// a static URL attribute (HTML attribute names are case-insensitive, #2613).
const setAttributeArgument = (node) => {
  if (memberName(node.callee) !== "setAttribute") return null;
  const name = propertyKeyName(node.arguments[0]);
  return name !== null && ELEMENT_URL_PROPERTIES.has(name.toLowerCase()) ? 1 : null;
};

// `location.href = ...`, `location.pathname = ...`, `window.location = ...`.
// A plain `customer.location` field is not a navigation sink (#2084).
const locationTarget = (node) => {
  if (node?.type === "Identifier") return node.name === "location";
  if (node?.type !== "MemberExpression") return false;
  const property = memberName(node);
  if (property === "location") return LOCATION_HOLDERS.has(rootName(node.object));
  if (!LOCATION_PROPERTIES.has(property)) return false;
  return isLocationObject(node.object);
};

const isFixedUrl = (candidate) => FIXED_URL.test(candidate.text);

// An app path or an absolute URL in a fetch argument, a `new URL` first
// argument, or a JSX URL attribute. The kernel's own error endpoint is the one
// fixed URL browser code may name.
const argumentReported = (node, { allowKernel = false, bare = false } = {}) => {
  if (!node) return false;
  return evaluate(node).some((candidate) => {
    const matches = bare
      ? LEADING_URL.test(candidate.text) || LEADING_SCHEME.test(candidate.text)
      : isFixedUrl(candidate);
    return matches && !(allowKernel && !candidate.open && candidate.text === KERNEL_ERROR_PATH);
  });
};

// The kernel's own error endpoint is the one fixed URL browser code may name;
// a static template form of it is in a URL context but not a finding.
const isKernelErrorArgument = (node) =>
  Boolean(
    node &&
    evaluate(node).some((candidate) => !candidate.open && candidate.text === KERNEL_ERROR_PATH),
  );

const checkArgument = (context, node, options) => {
  if (argumentReported(node, options)) {
    context.report({ node, messageId: options?.bare ? "bare" : "built" });
  }
};

const isUrlAttribute = (attribute) => {
  if (attribute.name.type === "JSXNamespacedName") {
    return attribute.name.namespace.name === "xlink" && attribute.name.name.name === "href";
  }
  if (attribute.name.type !== "JSXIdentifier") return false;
  if (URL_ATTRIBUTES.has(attribute.name.name)) return true;
  return (
    attribute.name.name === "data" &&
    attribute.parent?.type === "JSXOpeningElement" &&
    attribute.parent.name.type === "JSXIdentifier" &&
    attribute.parent.name.name === "object"
  );
};

const attributeValue = (attribute) => {
  if (!attribute.value) return null;
  if (attribute.value.type === "Literal") return attribute.value;
  if (attribute.value.type === "JSXExpressionContainer") return attribute.value.expression;
  return null;
};

// A RegExp source is text, not a URL (#1526). The text classifier below
// covers it, together with every other use that only renders text (#2081).

// FE-18's String-method text use comes from the language, not a hand-picked
// subset: every String prototype method takes text arguments, and the listed
// ones return a string. `join`, `toLocaleString` and `toString` return a string
// for any receiver; the rest need a string receiver, resolved below.
const STRING_ARGUMENT_METHODS = new Set([
  "anchor",
  "at",
  "big",
  "blink",
  "bold",
  "charAt",
  "charCodeAt",
  "codePointAt",
  "concat",
  "endsWith",
  "fixed",
  "fontcolor",
  "fontsize",
  "includes",
  "indexOf",
  "isWellFormed",
  "italics",
  "lastIndexOf",
  "link",
  "localeCompare",
  "match",
  "matchAll",
  "normalize",
  "padEnd",
  "padStart",
  "repeat",
  "replace",
  "replaceAll",
  "search",
  "slice",
  "small",
  "split",
  "startsWith",
  "strike",
  "sub",
  "substr",
  "substring",
  "sup",
  "toLocaleLowerCase",
  "toLocaleUpperCase",
  "toLowerCase",
  "toString",
  "toUpperCase",
  "toWellFormed",
  "trim",
  "trimEnd",
  "trimStart",
  "valueOf",
]);
const STRING_RESULT_METHODS = new Set([
  "anchor",
  "at",
  "big",
  "blink",
  "bold",
  "charAt",
  "concat",
  "fixed",
  "fontcolor",
  "fontsize",
  "italics",
  "link",
  "normalize",
  "padEnd",
  "padStart",
  "repeat",
  "replace",
  "replaceAll",
  "slice",
  "small",
  "strike",
  "sub",
  "substr",
  "substring",
  "sup",
  "toLocaleLowerCase",
  "toLocaleUpperCase",
  "toLowerCase",
  "toString",
  "toUpperCase",
  "toWellFormed",
  "trim",
  "trimEnd",
  "trimStart",
  "valueOf",
]);
const STRING_RESULT_ANY_RECEIVER = new Set(["join", "toLocaleString", "toString"]);
const TEXT_RESULT_METHODS = new Set([
  ...STRING_ARGUMENT_METHODS,
  ...STRING_RESULT_METHODS,
  ...STRING_RESULT_ANY_RECEIVER,
]);
const TEXT_ARRAY_METHODS = new Set(["flatMap", "map"]);

// A lowercase JSX name is an intrinsic element; a component's props stay
// checked, because a component URL prop is not in the attribute list.
const isIntrinsicElement = (element) => {
  const name = element?.name;
  if (!name) return false;
  if (name.type === "JSXNamespacedName") return true;
  return name.type === "JSXIdentifier" && /^[a-z]/.test(name.name);
};

const attributeUse = (attribute) => {
  if (isUrlAttribute(attribute)) return "url";
  return isIntrinsicElement(attribute.parent) ? "text" : "other";
};

// The `t` helper is the one named `t` imported from an i18n module (or the
// namespace `i18n.t`); another i18n export and a local function named `t` are
// ordinary calls (#2128, #2134).
const I18N_SOURCE = /(?:^|\/)i18n$/;
const importDef = (identifier, context) => {
  if (identifier?.type !== "Identifier") return null;
  const sourceCode = context.sourceCode ?? context.getSourceCode();
  const variable = findVariable(sourceCode.getScope(identifier), identifier.name);
  return variable?.defs?.[0] ?? null;
};
const isI18nSource = (source) => typeof source === "string" && I18N_SOURCE.test(source);
const isI18nImport = (identifier, context) => {
  const def = importDef(identifier, context);
  if (def?.type !== "ImportBinding" || def.node?.type !== "ImportSpecifier") return false;
  if (def.node.imported?.name !== "t") return false;
  return isI18nSource(def.parent?.source?.value);
};
const isI18nNamespace = (identifier, context) => {
  const def = importDef(identifier, context);
  if (def?.type !== "ImportBinding" || def.node?.type !== "ImportNamespaceSpecifier") {
    return false;
  }
  return isI18nSource(def.parent?.source?.value);
};
const isI18nHelper = (callee, context) =>
  isI18nImport(callee, context) ||
  (callee?.type === "MemberExpression" &&
    memberName(callee) === "t" &&
    isI18nNamespace(callee.object, context));

// A recursion path, not a global visited set: two sibling references to the
// same binding or type are not a cycle (#2136).
const extendPath = (seen, key) => {
  if (seen.has(key)) return null;
  const next = new Set(seen);
  next.add(key);
  return next;
};

// The project's TypeScript program is the one type source (#2149): the rule
// asks the checker the configured projectService already built instead of
// re-deriving types from the AST. A file outside a project has no program,
// and then the AST forms below are the only source (fail closed: unknown is
// not text and is not a DOM Cache).
const parserServices = (context) => context.sourceCode?.parserServices ?? context.parserServices;

const typeAt = (node, context) => {
  const services = parserServices(context);
  const map = services?.esTreeNodeToTSNodeMap;
  if (!services?.program || !map) return null;
  const tsNode = map.get(node);
  return tsNode ? services.program.getTypeChecker().getTypeAtLocation(tsNode) : null;
};

const typeFromTypeNode = (node, context) => {
  const services = parserServices(context);
  const map = services?.esTreeNodeToTSNodeMap;
  if (!services?.program || !map) return null;
  const tsNode = map.get(node);
  return tsNode ? services.program.getTypeChecker().getTypeFromTypeNode(tsNode) : null;
};

const ABSENT_FLAGS = ts.TypeFlags.Undefined | ts.TypeFlags.Null | ts.TypeFlags.Void;

// A string, a string literal or a template, including `string | undefined`;
// `any`, `unknown` and a union with any other member do not count.
const isStringTypeAt = (node, context) => {
  const type = typeAt(node, context);
  if (!type) return false;
  const parts = type.isUnion?.() ? type.types : [type];
  const present = parts.filter((part) => !(part.flags & ABSENT_FLAGS));
  return present.length > 0 && present.every((part) => part.flags & ts.TypeFlags.StringLike);
};

// `string[]`/`readonly string[]` (and a tuple of strings): the element type
// the checker gives the array is a string.
const isStringArrayAt = (node, context) => {
  const type = typeAt(node, context);
  if (!type) return false;
  const parts = type.isUnion?.() ? type.types : [type];
  return parts.every((part) => {
    const element = part.getNumberIndexType?.();
    return Boolean(element) && Boolean(element.flags & ts.TypeFlags.StringLike);
  });
};

// The DOM's own Cache/CacheStorage: every declaration of the type comes from
// TypeScript's DOM lib. An app's imported, global or shadowed `Cache` is not
// the DOM one and stays a URL sink (FE-18, #2149).
const DOM_DECLARATION = /lib\.[^/\\]*dom[^/\\]*\.d\.ts$/;

const isDomType = (type) => {
  if (!type) return false;
  const symbol = type.aliasSymbol ?? type.getSymbol();
  const declarations = symbol?.declarations ?? [];
  return (
    declarations.length > 0 &&
    declarations.every((declaration) => DOM_DECLARATION.test(declaration.getSourceFile().fileName))
  );
};

const isDomCacheType = (typeNode, context) => isDomType(typeFromTypeNode(typeNode, context));
const isDomCacheTypeAt = (node, context) => isDomType(typeAt(node, context));

// The Cache API's `cache.fetch` reads a same-origin asset, not a URL the app
// builds (#1494). The receiver decides: the `caches` global, a
// `caches.open(...)` result (awaited, then-called, or assigned), or a
// `Cache`/`CacheStorage`-typed property or variable. A custom object named
// `cache` stays a URL sink (#2136).
const CACHE_STORAGE_GLOBAL = "caches";
const CACHE_PROPERTIES = new Set(["cache", "caches"]);
const CACHE_TYPES = new Set(["Cache", "CacheStorage"]);
const unwrapValue = (node) => {
  let current = node;
  while (current && (WRAPPERS.has(current.type) || current.type === "AwaitExpression")) {
    current = current.type === "AwaitExpression" ? current.argument : current.expression;
  }
  return current;
};

const isCacheType = (annotation, context) => {
  const type = annotation?.type === "TSTypeAnnotation" ? annotation.typeAnnotation : annotation;
  if (!type) return false;
  if (type.type === "TSTypeReference") {
    const name = typeNameOf(type.typeName);
    return CACHE_TYPES.has(name) && isDomCacheType(type, context);
  }
  if (type.type === "TSUnionType") {
    return type.types.every((member) => isCacheType(member, context));
  }
  return false;
};

// `caches.open(...).then((cache) => cache.fetch(...))`: the parameter is the
// opened Cache, resolved through the callback and the call chain.
const parameterIsOpenedCache = (def, context, seen) => {
  const fn = def.name?.parent;
  if (!fn || (fn.type !== "ArrowFunctionExpression" && fn.type !== "FunctionExpression")) {
    return false;
  }
  if (fn.params?.[0] !== def.name) return false;
  const call = fn.parent;
  if (call?.type !== "CallExpression" || call.arguments[0] !== fn) return false;
  if (memberName(call.callee) !== "then") return false;
  return isCachesOpenCall(call.callee.object, context, seen);
};

const isCachesOpenCall = (node, context, seen) => {
  const call = unwrapValue(node);
  return (
    call?.type === "CallExpression" &&
    memberName(call.callee) === "open" &&
    isCacheStorageExpression(call.callee.object, context, seen)
  );
};

const isCacheStorageExpression = (node, context, seen = new Set()) => {
  const current = unwrapValue(node);
  if (!current) return false;
  if (current.type === "Identifier") {
    // The DOM global is the only `caches` that is a CacheStorage by itself; a
    // declared `caches` resolves like any other binding, and the type must be
    // the DOM's CacheStorage, not an app's type of the same name (#2149).
    if (current.name === CACHE_STORAGE_GLOBAL && !importDef(current, context)) {
      return isDomCacheTypeAt(current, context);
    }
    const def = importDef(current, context);
    if (!def) return false;
    const next = extendPath(seen, def);
    if (!next) return false;
    const annotation = def.name?.typeAnnotation ?? def.node?.id?.typeAnnotation;
    if (isCacheType(annotation, context)) return true;
    if (def.type === "Parameter" && parameterIsOpenedCache(def, context, next)) return true;
    if (def.type === "Variable" && def.node?.init) {
      return (
        isCachesOpenCall(def.node.init, context, next) ||
        isCacheStorageExpression(def.node.init, context, next)
      );
    }
    return false;
  }
  if (current.type === "MemberExpression") {
    if (!CACHE_PROPERTIES.has(memberName(current))) return false;
    return isCacheType(typeOfNode(current, context, new Set(seen)), context);
  }
  return false;
};

const isCacheFetch = (callee, context) =>
  callee?.type === "MemberExpression" &&
  memberName(callee) === "fetch" &&
  isCacheStorageExpression(callee.object, context);

// The same-file type source, the fallback when a file has no TypeScript
// program: top-level interfaces, type aliases and classes, with export
// wrappers unwrapped. A type the index cannot see is unknown and reports.
const declarationIndex = new WeakMap();

const typeNameOf = (node) => {
  if (node?.type === "Identifier") return node.name;
  if (node?.type === "TSQualifiedName") return typeNameOf(node.right);
  if (node?.type === "TSExpressionWithTypeArguments" || node?.type === "TSInterfaceHeritage") {
    return typeNameOf(node.expression);
  }
  return null;
};

const typeDeclaration = (name, context) => {
  if (!name) return null;
  const sourceCode = context.sourceCode ?? context.getSourceCode();
  let index = declarationIndex.get(sourceCode);
  if (!index) {
    index = new Map();
    for (const statement of sourceCode.ast.body) {
      const declaration =
        (statement.type === "ExportNamedDeclaration" ||
          statement.type === "ExportDefaultDeclaration") &&
        statement.declaration
          ? statement.declaration
          : statement;
      if (declaration?.type === "TSInterfaceDeclaration" && declaration.id?.name) {
        index.set(declaration.id.name, declaration);
      } else if (declaration?.type === "TSTypeAliasDeclaration" && declaration.id?.name) {
        index.set(declaration.id.name, declaration.typeAnnotation);
      } else if (declaration?.type === "ClassDeclaration" && declaration.id?.name) {
        index.set(declaration.id.name, declaration);
      }
    }
    declarationIndex.set(sourceCode, index);
  }
  return index.get(name) ?? null;
};

const isStringType = (annotation) => {
  const type = annotation?.type === "TSTypeAnnotation" ? annotation.typeAnnotation : annotation;
  if (!type) return false;
  switch (type.type) {
    case "TSStringKeyword":
      return true;
    case "TSLiteralType":
      return typeof type.literal?.value === "string";
    case "TSUnionType":
      return type.types.every(
        (member) =>
          isStringType(member) ||
          member.type === "TSUndefinedKeyword" ||
          member.type === "TSNullKeyword",
      );
    case "TSParenthesizedType":
      return isStringType(type.typeAnnotation);
    default:
      return false;
  }
};

const propertyMember = (members, name) =>
  members.find(
    (entry) =>
      entry.type === "TSPropertySignature" &&
      (entry.key?.name === name || entry.key?.value === name),
  );

// An interface's own properties plus the members of every `extends` parent.
const interfaceMember = (declaration, name, context, seen) => {
  const next = extendPath(seen, declaration);
  if (!next) return null;
  const own = propertyMember(declaration.body?.body ?? [], name);
  if (own) return own.typeAnnotation ?? null;
  for (const heritage of declaration.extends ?? []) {
    const parent = typeDeclaration(typeNameOf(heritage), context);
    if (!parent) continue;
    const found = memberTypeOf(parent, name, context, next);
    if (found) return found;
  }
  return null;
};

const memberTypeOf = (type, name, context, seen = new Set()) => {
  if (!type || !name) return null;
  switch (type.type) {
    case "TSTypeAnnotation":
      return memberTypeOf(type.typeAnnotation, name, context, seen);
    case "TSTypeReference": {
      const typeName = typeNameOf(type.typeName);
      const next = extendPath(seen, typeName);
      if (!next) return null;
      return memberTypeOf(typeDeclaration(typeName, context), name, context, next);
    }
    case "TSInterfaceDeclaration":
      return interfaceMember(type, name, context, seen);
    case "TSTypeAliasDeclaration":
      return memberTypeOf(type.typeAnnotation, name, context, seen);
    case "TSTypeLiteral": {
      const member = propertyMember(type.members ?? [], name);
      return member?.typeAnnotation ?? null;
    }
    case "TSInterfaceBody": {
      const member = propertyMember(type.body ?? [], name);
      return member?.typeAnnotation ?? null;
    }
    case "TSIntersectionType": {
      for (const part of type.types) {
        const found = memberTypeOf(part, name, context, new Set(seen));
        if (found) return found;
      }
      return null;
    }
    case "TSUnionType": {
      const types = [];
      for (const part of type.types) {
        const found = memberTypeOf(part, name, context, new Set(seen));
        if (!found) return null;
        types.push(found.type === "TSTypeAnnotation" ? found.typeAnnotation : found);
      }
      return types.length > 0 ? { type: "TSUnionType", types } : null;
    }
    case "TSTypeOperator":
      return memberTypeOf(type.typeAnnotation, name, context, seen);
    case "ClassDeclaration":
    case "ClassExpression": {
      const member = type.body.body.find(
        (entry) =>
          (entry.type === "PropertyDefinition" || entry.type === "ClassProperty") &&
          (entry.key?.name === name || entry.key?.value === name),
      );
      return member?.typeAnnotation ?? member?.value ?? null;
    }
    case "ObjectExpression": {
      const member = type.properties.find(
        (entry) =>
          entry.type === "Property" && (entry.key?.name === name || entry.key?.value === name),
      );
      return member?.value ?? null;
    }
    case "NewExpression":
      return memberTypeOf(typeDeclaration(calleeName(type.callee), context), name, context, seen);
    default:
      return null;
  }
};

// The static type of an expression's receiver when the AST shows it: a
// parameter/variable annotation, a same-file interface/type alias/class,
// `this`, an object literal, or a `new` instance. An unresolvable member stays
// unknown (and reports), so a custom client's member call is not text.
const typeOfNode = (node, context, seen = new Set()) => {
  if (!node) return null;
  if (node.type === "Identifier") {
    const def = importDef(node, context);
    if (!def) return null;
    const next = extendPath(seen, def);
    if (!next) return null;
    const annotation = def.name?.typeAnnotation ?? def.node?.id?.typeAnnotation;
    if (annotation?.typeAnnotation) return annotation.typeAnnotation;
    if (def.type === "Variable" && def.node?.init) {
      return def.node.init.type === "ObjectExpression"
        ? def.node.init
        : typeOfNode(def.node.init, context, next);
    }
    return null;
  }
  if (node.type === "MemberExpression") {
    const next = extendPath(seen, node);
    if (!next) return null;
    return memberTypeOf(typeOfNode(node.object, context, next), memberName(node), context, next);
  }
  if (node.type === "ThisExpression") {
    let current = node.parent;
    while (current && current.type !== "ClassDeclaration" && current.type !== "ClassExpression") {
      current = current.parent;
    }
    return current ?? null;
  }
  if (node.type === "NewExpression") {
    return typeDeclaration(calleeName(node.callee), context);
  }
  if (node.type === "AwaitExpression") return typeOfNode(node.argument, context, seen);
  if (WRAPPERS.has(node.type)) return typeOfNode(node.expression, context, seen);
  return null;
};

// A string array's `at()` result is a string (or undefined); the typed array
// is what tells the rule it is a string use, not the method name (#2136).
const isStringArrayType = (annotation) => {
  const type = annotation?.type === "TSTypeAnnotation" ? annotation.typeAnnotation : annotation;
  if (!type) return false;
  if (type.type === "TSArrayType") return isStringType(type.elementType);
  if (type.type === "TSTypeOperator") return isStringArrayType(type.typeAnnotation);
  if (type.type === "TSTypeReference") {
    const name = typeNameOf(type.typeName);
    if (name !== "Array" && name !== "ReadonlyArray") return false;
    const arguments_ = type.typeArguments ?? type.typeParameters;
    return isStringType(arguments_?.params?.[0]);
  }
  if (type.type === "TSUnionType") return type.types.every(isStringArrayType);
  return false;
};

const isStringArrayExpression = (node, context, seen = new Set()) => {
  if (!node) return false;
  if (isStringArrayAt(node, context)) return true;
  if (node.type === "Identifier") {
    const def = importDef(node, context);
    if (!def) return false;
    const next = extendPath(seen, def);
    if (!next) return false;
    const annotation = def.name?.typeAnnotation ?? def.node?.id?.typeAnnotation;
    if (annotation) return isStringArrayType(annotation);
    if (def.type === "Variable" && def.node?.init) {
      return isStringArrayExpression(def.node.init, context, next);
    }
    return false;
  }
  if (node.type === "ArrayExpression") {
    return node.elements.every(
      (element) => element && isStringExpression(element, context, new Set(seen)),
    );
  }
  if (node.type === "CallExpression") {
    if (memberName(node.callee) === "split") {
      return isStringExpression(node.callee.object, context, new Set(seen));
    }
    return false;
  }
  if (WRAPPERS.has(node.type)) return isStringArrayExpression(node.expression, context, seen);
  return false;
};

// A receiver is a string only when the AST shows it: a literal, a template or
// concatenation, a string-typed parameter or variable (including
// `string | undefined`/`null`), a typed member or `this`, a string-returning
// method call, or an i18n `t` result. A method name alone does not make the
// receiver a string, so `cache.match`, a custom `service.replace` and a
// custom call-result chain stay checked (#2128, #2134). Each branch gets its
// own path copy, so two sibling references are not a cycle (#2136).
const isStringExpression = (node, context, seen = new Set()) => {
  if (!node) return false;
  if (isStringTypeAt(node, context)) return true;
  switch (node.type) {
    case "Literal":
      return typeof node.value === "string";
    case "TemplateLiteral":
      return true;
    case "BinaryExpression":
      return (
        node.operator === "+" &&
        (isStringExpression(node.left, context, new Set(seen)) ||
          isStringExpression(node.right, context, new Set(seen)))
      );
    case "ConditionalExpression":
      return (
        isStringExpression(node.consequent, context, new Set(seen)) &&
        isStringExpression(node.alternate, context, new Set(seen))
      );
    case "LogicalExpression":
      return (
        isStringExpression(node.left, context, new Set(seen)) &&
        isStringExpression(node.right, context, new Set(seen))
      );
    case "SequenceExpression":
      return isStringExpression(node.expressions.at(-1), context, seen);
    case "Identifier": {
      const def = importDef(node, context);
      if (!def) return false;
      const next = extendPath(seen, def);
      if (!next) return false;
      const annotation = def.name?.typeAnnotation ?? def.node?.id?.typeAnnotation;
      if (annotation) return isStringType(annotation);
      if (def.type === "Variable" && def.node?.init) {
        return isStringExpression(def.node.init, context, next);
      }
      return false;
    }
    case "MemberExpression": {
      const type = typeOfNode(node, context, new Set(seen));
      if (!type) return false;
      if (type.type === "TSTypeAnnotation") return isStringType(type);
      return isStringExpression(type, context, new Set(seen));
    }
    case "CallExpression": {
      if (node.callee.type === "Identifier" && node.callee.name === "String") return true;
      if (isI18nHelper(node.callee, context)) return true;
      if (node.callee.type === "MemberExpression") {
        const method = memberName(node.callee);
        if (method === null) return false;
        // A string-returning result needs a string receiver, except the
        // forms that return a string for any value.
        if (STRING_RESULT_ANY_RECEIVER.has(method)) return true;
        const receiver = node.callee.object;
        if (method === "at" && isStringArrayExpression(receiver, context, new Set(seen))) {
          return true;
        }
        if (!STRING_RESULT_METHODS.has(method)) return false;
        return isStringExpression(receiver, context, new Set(seen));
      }
      return false;
    }
    default:
      return WRAPPERS.has(node.type) ? isStringExpression(node.expression, context, seen) : false;
  }
};

// The URL argument of a call or constructor, the way inUrlContext reads it.
// Only the sinks the rule reports count: a Cache API `cache.fetch` argument
// is text, not browser fetch (#1494); any other `.fetch` is a URL sink
// (#2128).
const isUrlArgument = (call, child, context) => {
  if (call.type === "CallExpression") {
    if (isBrowserFetch(call.callee)) return call.arguments[0] === child;
    if (memberName(call.callee) === "fetch" && !isCacheFetch(call.callee, context)) {
      return call.arguments[0] === child;
    }
    const index = navigationArgument(call, context);
    if (index !== null) return call.arguments[index] === child;
    const xhr = xhrArgument(call);
    if (xhr !== null) return call.arguments[xhr] === child;
    const attribute = setAttributeArgument(call);
    return attribute !== null && call.arguments[attribute] === child;
  }
  const name = calleeName(call.callee);
  if (name === "URL") return call.arguments[0] === child || call.arguments[1] === child;
  return URL_CONSTRUCTORS.has(name) && call.arguments[0] === child;
};

const isFunctionNode = (node) =>
  node?.type === "ArrowFunctionExpression" ||
  node?.type === "FunctionExpression" ||
  node?.type === "FunctionDeclaration";

// A `.map`/`.flatMap` callback inline as the first argument (#2136, #2129).
const inlineMappedCall = (fn) => {
  const call = fn?.parent;
  if (call?.type !== "CallExpression" || call.arguments[0] !== fn) return null;
  return TEXT_ARRAY_METHODS.has(memberName(call.callee)) ? call : null;
};

// FE-18: "a variable exported ... still reports". A function is a value too,
// so an exported declaration or binding never counts as text.
const isExported = (node) =>
  node?.parent?.type === "ExportNamedDeclaration" ||
  node?.parent?.type === "ExportDefaultDeclaration";

// A named `.map`/`.flatMap` callback is text only when every read reference of
// the function is the first argument of one, and every such call renders text
// — the same every-use proof `bindingUse` gives a variable (#2149, #2161).
// One text map beside one URL map, or an exported helper, stays "other".
const namedCallbackIsText = (fn, context, seen) => {
  let declaration = null;
  if (fn?.type === "FunctionDeclaration") {
    declaration = fn;
  } else if (fn?.parent?.type === "VariableDeclarator" && fn.parent.init === fn) {
    declaration = fn.parent;
  }
  if (!declaration) return false;
  if (isExported(declaration) || isExported(declaration.parent)) return false;

  const id = declaration.id;
  if (id?.type !== "Identifier") return false;

  const sourceCode = context.sourceCode ?? context.getSourceCode();
  const variable = findVariable(sourceCode.getScope(fn), id.name);
  const references = variable?.references.filter((reference) => reference.isRead()) ?? [];
  if (references.length === 0) return false;
  return references.every((reference) => {
    const call = reference.identifier.parent;
    if (call?.type !== "CallExpression" || call.arguments[0] !== reference.identifier) return false;
    if (!TEXT_ARRAY_METHODS.has(memberName(call.callee))) return false;
    return consumption(call, context, new Set(seen)) === "text";
  });
};

// A variable binding is text only when the declaration is not exported and
// every read use is text; a variable exported or used in a URL sink reports.
const bindingUse = (declarator, context, seen) => {
  if (declarator.id.type !== "Identifier") return "other";
  if (
    declarator.parent?.parent?.type === "ExportNamedDeclaration" ||
    declarator.parent?.parent?.type === "ExportDefaultDeclaration"
  ) {
    return "other";
  }
  if (seen.has(declarator)) return "text";
  const next = new Set(seen);
  next.add(declarator);
  const sourceCode = context.sourceCode ?? context.getSourceCode();
  const variable = findVariable(sourceCode.getScope(declarator), declarator.id.name);
  if (!variable) return "other";
  const reads = variable.references.filter((reference) => reference.isRead());
  if (reads.length === 0) return "text";
  return reads.every(
    (reference) => consumption(reference.identifier, context, new Set(next)) === "text",
  )
    ? "text"
    : "other";
};

// A value inside a JSON literal serialized by the global `JSON.stringify`, or
// inside the options argument of a fetch call, is data, not a URL (#2086). A
// shadowed `JSON` is not the global serializer and stays outside this seam.
const isGlobalJsonStringify = (callee, context) => {
  if (callee?.type !== "MemberExpression" || memberName(callee) !== "stringify") return false;
  const object = callee.object;
  if (object?.type !== "Identifier" || object.name !== "JSON") return false;
  const sourceCode = context.sourceCode ?? context.getSourceCode();
  const variable = findVariable(sourceCode.getScope(object), "JSON");
  return !variable || variable.defs.length === 0;
};

const isFetchCall = (call, context) =>
  isBrowserFetch(call.callee) ||
  (call.callee?.type === "MemberExpression" &&
    memberName(call.callee) === "fetch" &&
    !isCacheFetch(call.callee, context));

// Follow an expression through object and array literals to a data boundary:
// the first argument of the global `JSON.stringify` or the options second
// argument of a fetch call. Any other parent stops the walk, so a URL sink
// inside a payload still reports.
const isPayloadData = (node, context) => {
  let current = node;
  for (;;) {
    const parent = current.parent;
    if (!parent) return false;
    if (parent.type === "Property" && parent.value === current) {
      current = parent;
      continue;
    }
    if (parent.type === "SpreadElement" && parent.argument === current) {
      current = parent;
      continue;
    }
    if (parent.type === "ObjectExpression" || parent.type === "ArrayExpression") {
      if (
        parent.type === "ObjectExpression" &&
        current.type !== "Property" &&
        current.type !== "SpreadElement"
      ) {
        return false;
      }
      if (parent.type === "ArrayExpression" && !parent.elements.includes(current)) return false;
      current = parent;
      continue;
    }
    if (parent.type === "CallExpression" && parent.arguments.includes(current)) {
      if (parent.arguments[0] === current && isGlobalJsonStringify(parent.callee, context)) {
        return true;
      }
      if (parent.arguments[1] === current && isFetchCall(parent, context)) return true;
      return false;
    }
    return false;
  }
};

// The consumption of a value: "text" when every use renders text, "url" when
// a URL sink takes it, "other" when it escapes the rule (an export, an
// unknown call, a property). One classifier follows the value through
// composition, JSX, String methods, the `t` helper, a `.map` result and a
// variable binding, so a text use one step away from the expression counts
// (#2081, owner reading in #2062; the receiver source is #2136).
//
// The walk is cycle-safe by construction (#2167): a node reached again while
// its own consumption is still being decided answers "other" (fail closed),
// so a recursive binding or a recursive `.map` helper reaches a fixpoint
// instead of overflowing the stack. Callers no longer have to thread a
// visited set to stay safe.
const consumptionResults = new WeakMap();

const consumption = (node, context, seen = new Set()) => {
  if (!node) return "other";
  const known = consumptionResults.get(node);
  if (known === "in-progress") return "other";
  if (typeof known === "string") return known;

  consumptionResults.set(node, "in-progress");
  const result = consumptionWalk(node, context, seen);
  consumptionResults.set(node, result);
  return result;
};

const consumptionWalk = (node, context, seen = new Set()) => {
  let current = node;
  for (;;) {
    if (isPayloadData(current, context)) return "text";
    const parent = current.parent;
    if (!parent) return "other";
    if (WRAPPERS.has(parent.type)) {
      current = parent;
      continue;
    }
    if (
      parent.type === "SequenceExpression" ||
      parent.type === "ConditionalExpression" ||
      parent.type === "LogicalExpression" ||
      parent.type === "TemplateLiteral" ||
      (parent.type === "BinaryExpression" && parent.operator === "+")
    ) {
      if (parent.type === "SequenceExpression" && parent.expressions.at(-1) !== current) {
        return "other";
      }
      current = parent;
      continue;
    }
    if (parent.type === "JSXExpressionContainer") {
      const holder = parent.parent;
      if (holder?.type === "JSXElement" || holder?.type === "JSXFragment") return "text";
      if (holder?.type === "JSXAttribute") return attributeUse(holder);
      return "other";
    }
    if (parent.type === "ArrowFunctionExpression" && parent.body === current) {
      const call = inlineMappedCall(parent);
      if (call) {
        current = call;
        continue;
      }
      return namedCallbackIsText(parent, context, seen) ? "text" : "other";
    }
    if (parent.type === "ReturnStatement" && parent.argument === current) {
      const block = parent.parent;
      const fn = block?.parent;
      if (block?.type !== "BlockStatement" || !isFunctionNode(fn) || fn.body !== block) {
        return "other";
      }
      const call = inlineMappedCall(fn);
      if (call) {
        current = call;
        continue;
      }
      return namedCallbackIsText(fn, context, seen) ? "text" : "other";
    }
    if (parent.type === "CallExpression" || parent.type === "NewExpression") {
      if (isUrlArgument(parent, current, context)) return "url";
      if (!parent.arguments.includes(current)) return "other";
      const callee = calleeName(parent.callee);
      if (callee === "RegExp") return "text";
      if (parent.type === "CallExpression") {
        const method = parent.callee.type === "MemberExpression" ? memberName(parent.callee) : null;
        if (
          method !== null &&
          STRING_ARGUMENT_METHODS.has(method) &&
          isStringExpression(parent.callee.object, context)
        ) {
          return "text";
        }
        if (isI18nHelper(parent.callee, context)) return "text";
        if (isCacheFetch(parent.callee, context)) return "text"; // cache.fetch, a same-origin asset
      }
      return "other";
    }
    if (parent.type === "MemberExpression" && parent.object === current) {
      const method = memberName(parent);
      if (
        method !== null &&
        TEXT_RESULT_METHODS.has(method) &&
        (STRING_RESULT_ANY_RECEIVER.has(method) ||
          isStringExpression(current, context, new Set(seen)) ||
          (method === "at" && isStringArrayExpression(current, context, new Set(seen)))) &&
        parent.parent?.type === "CallExpression" &&
        parent.parent.callee === parent
      ) {
        current = parent.parent;
        continue;
      }
      return "other";
    }
    if (parent.type === "VariableDeclarator" && parent.init === current) {
      return bindingUse(parent, context, seen);
    }
    return "other";
  }
};

// True when the node is the URL argument of a sink, not merely inside the
// call: a string in a fetch's options object stays in the bare check (#2073).
const inUrlContext = (node, context) => {
  let child = node;
  for (let current = node.parent; current; child = current, current = current.parent) {
    if (current.type === "CallExpression" && isUrlArgument(current, child, context)) {
      if (isBrowserFetch(current.callee) && isKernelErrorArgument(child)) return true;
      return argumentReported(child, { allowKernel: isBrowserFetch(current.callee) });
    }
    if (current.type === "NewExpression") {
      const name = calleeName(current.callee);
      if (name === "URL" && (current.arguments[0] === child || current.arguments[1] === child)) {
        return argumentReported(child);
      }
      if (URL_CONSTRUCTORS.has(name) && current.arguments[0] === child) {
        return argumentReported(child);
      }
    }
    if (current.type === "JSXAttribute") {
      return isUrlAttribute(current) && argumentReported(attributeValue(current));
    }
    if (
      current.type === "AssignmentExpression" &&
      current.operator === "=" &&
      (locationTarget(current.left) || elementUrlTarget(current.left)) &&
      current.right === child
    ) {
      return argumentReported(child);
    }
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
    messages: { built: URL_MESSAGE, base: BASE_MESSAGE, bare: URL_MESSAGE },
  },
  create(context) {
    return {
      CallExpression(node) {
        if (isBrowserFetch(node.callee)) {
          checkArgument(context, node.arguments[0], { allowKernel: true });
        }
        if (
          memberName(node.callee) === "fetch" &&
          !isBrowserFetch(node.callee) &&
          !isCacheFetch(node.callee, context)
        ) {
          checkArgument(context, node.arguments[0]);
        }
        const index = navigationArgument(node, context);
        if (index !== null) checkArgument(context, node.arguments[index]);
        const xhr = xhrArgument(node);
        if (xhr !== null) checkArgument(context, node.arguments[xhr]);
        const attribute = setAttributeArgument(node);
        if (attribute !== null) checkArgument(context, node.arguments[attribute]);
      },
      AssignmentExpression(node) {
        if (node.operator === "=" && (locationTarget(node.left) || elementUrlTarget(node.left))) {
          checkArgument(context, node.right);
        }
      },
      NewExpression(node) {
        const name = calleeName(node.callee);
        if (!URL_CONSTRUCTORS.has(name)) return;
        checkArgument(context, node.arguments[0]);
        if (name !== "URL") return;
        const base = node.arguments[1];
        if (base && evaluate(base).some((candidate) => EXTERNAL_ORIGIN.test(candidate.text))) {
          context.report({ node: base, messageId: "base" });
        }
      },
      JSXAttribute(node) {
        if (isUrlAttribute(node)) checkArgument(context, attributeValue(node));
      },
      TemplateLiteral(node) {
        if (inUrlContext(node, context) || isLeftOfConcat(node)) return;
        if (consumption(node, context) === "text") return;
        checkArgument(context, node, { bare: true });
      },
      BinaryExpression(node) {
        if (node.operator !== "+") return;
        if (inUrlContext(node, context) || isLeftOfConcat(node)) return;
        if (consumption(node, context) === "text") return;
        checkArgument(context, node, { bare: true });
      },
    };
  },
};

const ROLE_QUERY_NAME = /^(?:get|query|find)(?:All)?ByRole$/;
const TEST_I18N_MODULE = /(^|\/)test_i18n$/;
const ROLE_NAME_MESSAGE =
  "Take the accessible name from a direct i18nName(...) call imported from a test_i18n module (TS-04).";

// The callee is unwrapped so a parenthesized, asserted or computed call still
// matches. A destructured alias (`const { getByRole: q } = render()`) and
// `.call` remain outside the predicate: resolving an alias needs a scope-aware
// binding model, and the form is rare (#1143 records the limit).
const roleQuery = (node) => {
  if (node.type !== "CallExpression") return false;
  const callee = unwrapExpression(node.callee);
  if (callee.type === "Identifier") return ROLE_QUERY_NAME.test(callee.name);
  return ROLE_QUERY_NAME.test(memberName(callee) ?? "");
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

// TS-04: the accessible name is a direct call to the shared i18n helper. The
// owner's loop-detection decision (#1693, 2026-12-03) replaced the old
// literal/hoisting/scope-tracking negative rule with this one positive check:
// anything else is a finding, including a parameter, a member expression, a
// conditional, a template, or an identifier that only points at a call.
const WRAPPER_TYPES = new Set([
  "TSAsExpression",
  "TSSatisfiesExpression",
  "TSNonNullExpression",
  "TSTypeAssertion",
  "ChainExpression",
  "ParenthesizedExpression",
]);

const unwrapExpression = (node) => {
  let current = node;
  while (current && WRAPPER_TYPES.has(current.type)) current = current.expression;
  return current;
};

// TS-04 role-name owner: this is the only guard that checks a role query's
// accessible name. `script/ci/test_selectors` checks text and CSS selectors
// only, so the two can no longer disagree (#1713).
const roleNameFromI18n = {
  meta: {
    type: "problem",
    docs: {
      description: "A role query takes its accessible name from a direct i18n helper call (TS-04).",
    },
    schema: [],
    messages: { helper: ROLE_NAME_MESSAGE },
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
    const helperImport = (variable, namespace) =>
      variable.defs.some((definition) => {
        if (definition.type !== "ImportBinding") return false;
        const module = definition.parent?.source?.value;
        if (typeof module !== "string" || !TEST_I18N_MODULE.test(module)) return false;
        if (namespace) return definition.node?.type === "ImportNamespaceSpecifier";
        return (
          definition.node?.type === "ImportSpecifier" &&
          definition.node.imported?.name === "i18nName"
        );
      });
    const i18nNameCall = (node) => {
      if (!node || node.type !== "CallExpression") return false;
      const callee = unwrapExpression(node.callee);
      if (callee.type === "Identifier") {
        const variable = findVariable(callee, callee.name);
        return Boolean(variable && helperImport(variable, false));
      }
      if (callee.type !== "MemberExpression" || memberName(callee) !== "i18nName") return false;
      const object = unwrapExpression(callee.object);
      if (object.type !== "Identifier") return false;
      const variable = findVariable(object, object.name);
      return Boolean(variable && helperImport(variable, true));
    };
    return {
      CallExpression(node) {
        if (!roleQuery(node)) return;
        const options = node.arguments[1];
        const value = unwrapExpression(directNameValue(options));
        // No direct `name` (including a nested one) is the same finding as a
        // name that is not the helper: TS-04 requires the direct call.
        if (!value || !i18nNameCall(value)) {
          context.report({ node: value ?? options ?? node, messageId: "helper" });
        }
      },
    };
  },
};

// FE-04: a state hook reached through a namespace or default import of react,
// `React.useState`, `R.useState`, `React["useState"]`, `React!.useState`, or a
// destructuring of that import. 09 names the React import, not the member name
// alone, so a same-named member on another object is not a finding (#2530).
const reactImportOf = (scope, name) => {
  const variable = findVariable(scope, name);
  if (!variable) return false;
  return variable.defs.some(
    (definition) =>
      definition.type === "ImportBinding" &&
      definition.parent?.source?.value === "react" &&
      (definition.node?.type === "ImportDefaultSpecifier" ||
        definition.node?.type === "ImportNamespaceSpecifier" ||
        (definition.node?.type === "ImportSpecifier" &&
          definition.node.imported?.name === "default")),
  );
};

const noStateHooks = {
  meta: {
    type: "problem",
    docs: {
      description: "React state hooks go through @core's wrappers (FE-04).",
    },
    schema: [],
    messages: { hook: STATE_HOOKS_MESSAGE },
  },
  create(context) {
    const sourceCode = context.sourceCode ?? context.getSourceCode();
    const reactMember = (node) => {
      const object = unwrapExpression(node.object);
      if (object?.type !== "Identifier" || !reactImportOf(sourceCode.getScope(node), object.name)) {
        return null;
      }
      const name = memberName(node);
      return name && STATE_HOOKS.includes(name) ? name : null;
    };
    return {
      MemberExpression(node) {
        if (reactMember(node)) context.report({ node, messageId: "hook" });
      },
      VariableDeclarator(node) {
        if (node.id.type !== "ObjectPattern") return;
        const source = unwrapExpression(node.init);
        if (source?.type !== "Identifier") return;
        if (!reactImportOf(sourceCode.getScope(node), source.name)) return;
        for (const property of node.id.properties) {
          if (property.type !== "Property") continue;
          const name = propertyKeyName(property.key);
          if (name && STATE_HOOKS.includes(name))
            context.report({ node: property, messageId: "hook" });
        }
      },
    };
  },
};

// ARCH-10: only the page resolver imports @engines/. no-restricted-imports does
// not visit ImportExpression in ESLint 9.39.5, so one selector covers literal
// and no-substitution template dynamic imports; the page-resolver block turns
// it off (#2089).
const ENGINES_IMPORT_SELECTOR =
  "ImportExpression:matches([source.value=/^@engines\\//], " +
  "[source.type='TemplateLiteral'][source.expressions.length=0]" +
  "[source.quasis.0.value.cooked=/^@engines\\//])";

const noEnginesImports = {
  meta: {
    type: "problem",
    docs: {
      description: "Only the page resolver imports @engines/ (ARCH-10).",
    },
    schema: [],
    messages: { restricted: ENGINES_IMPORT_MESSAGE },
  },
  create(context) {
    return {
      [ENGINES_IMPORT_SELECTOR](node) {
        context.report({ node, messageId: "restricted" });
      },
    };
  },
};

// FE-18: dangerouslySetInnerHTML never enters React props, whether written as
// a JSX attribute (react/no-danger), an object property, or a member (#2089).
const noDangerousHtml = {
  meta: {
    type: "problem",
    docs: {
      description: "Do not use dangerouslySetInnerHTML in props or object data (FE-18).",
    },
    schema: [],
    messages: { dangerous: DANGEROUS_HTML_MESSAGE },
  },
  create(context) {
    return {
      Property(node) {
        if (propertyKeyName(node.key) === "dangerouslySetInnerHTML") {
          context.report({ node, messageId: "dangerous" });
        }
      },
      MemberExpression(node) {
        if (memberName(node) === "dangerouslySetInnerHTML") {
          context.report({ node, messageId: "dangerous" });
        }
      },
    };
  },
};

// FE-08: the design-system libraries are imported only inside design_system.
// ESLint 9.39.5 no-restricted-imports does not visit ImportExpression, so one
// selector over the same package list covers literal and no-substitution
// template dynamic imports; the config turns the rule off inside design_system.
const noDesignSystemLibraries = {
  meta: {
    type: "problem",
    docs: {
      description: "Design-system libraries are imported only inside design_system (FE-08).",
    },
    schema: [],
    messages: { restricted: DESIGN_SYSTEM_LIBRARIES_MESSAGE },
  },
  create(context) {
    return {
      [DESIGN_SYSTEM_IMPORT_SELECTOR](node) {
        context.report({ node, messageId: "restricted" });
      },
    };
  },
};

export default {
  meta: { name: "rafelo" },
  rules: {
    "skip-needs-issue": skipNeedsIssue,
    "no-built-url": noBuiltUrl,
    "role-name-from-i18n": roleNameFromI18n,
    "no-state-hooks": noStateHooks,
    "no-design-system-libraries": noDesignSystemLibraries,
    "no-engines-imports": noEnginesImports,
    "no-dangerous-html": noDangerousHtml,
  },
};
