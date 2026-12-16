type MermaidModule = typeof import("mermaid");

let mermaidPromise: Promise<MermaidModule> | undefined;
let renderCounter = 0;
let renderGeneration = 0;

function loadMermaid(): Promise<MermaidModule> {
  mermaidPromise ??= import("mermaid").then((module) => module.default);
  return mermaidPromise;
}

function cssToken(styles: CSSStyleDeclaration, name: string, fallback: string): string {
  const value = styles.getPropertyValue(name).trim();
  return value || fallback;
}

function themeVariables() {
  const root = document.documentElement;
  const styles = getComputedStyle(root);
  const dark = root.dataset.theme !== "light";
  const panel = cssToken(styles, "--bp-panel", dark ? "#1a2028" : "#ffffff");
  const code = cssToken(styles, "--bp-code", dark ? "#0d1015" : "#f0f2f5");
  const line = cssToken(styles, "--bp-line", dark ? "#2a333f" : "#d5dbe3");
  const text = cssToken(styles, "--bp-text", dark ? "#e8ecf2" : "#1e1a1d");
  const muted = cssToken(styles, "--bp-muted", dark ? "#9aa4b2" : "#525c69");
  const red = cssToken(styles, "--bp-red", dark ? "#ff5a5f" : "#d30001");
  const font = getComputedStyle(document.body).fontFamily;
  return {
    darkMode: dark,
    background: panel,
    mainBkg: panel,
    primaryColor: panel,
    primaryTextColor: text,
    primaryBorderColor: line,
    secondaryColor: code,
    secondaryTextColor: text,
    secondaryBorderColor: line,
    tertiaryColor: panel,
    tertiaryTextColor: text,
    tertiaryBorderColor: line,
    lineColor: muted,
    textColor: text,
    nodeTextColor: text,
    nodeBorder: line,
    clusterBkg: code,
    clusterBorder: line,
    titleColor: text,
    edgeLabelBackground: panel,
    labelTextColor: text,
    labelBoxBkgColor: panel,
    labelBoxBorderColor: line,
    loopTextColor: text,
    activationBkgColor: code,
    activationBorderColor: red,
    sequenceNumberColor: panel,
    actorBkg: panel,
    actorBorder: red,
    actorTextColor: text,
    actorLineColor: line,
    signalColor: muted,
    signalTextColor: text,
    noteBkgColor: code,
    noteBorderColor: line,
    noteTextColor: text,
    fontFamily: font,
    fontSize: "14px",
  };
}

function configure(mermaid: MermaidModule) {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: "strict",
    suppressErrorRendering: true,
    theme: "base",
    layout: "dagre",
    fontFamily: getComputedStyle(document.body).fontFamily,
    themeVariables: themeVariables(),
    flowchart: { useMaxWidth: false, htmlLabels: true, curve: "basis" },
    sequence: { useMaxWidth: false },
  });
}

function labelFor(block: HTMLElement, canvas: HTMLElement): string {
  const provided = canvas.dataset.mermaidLabel ?? "";
  if (provided && provided !== "Mermaid diagram") return provided;
  const headingSelector = "h1, h2, h3, h4, h5, h6";
  let node: Element | null = block;
  while (node && node !== document.body) {
    let sibling = node.previousElementSibling;
    while (sibling) {
      if (sibling.matches(headingSelector)) {
        return `${sibling.textContent?.trim() ?? ""} — Mermaid diagram`;
      }
      const heading = sibling.querySelector(headingSelector);
      if (heading) return `${heading.textContent?.trim() ?? ""} — Mermaid diagram`;
      sibling = sibling.previousElementSibling;
    }
    node = node.parentElement;
  }
  const pageTitle = document.querySelector("h1")?.textContent?.trim();
  return `${pageTitle || "Mermaid"} — diagram`;
}

async function renderBlock(mermaid: MermaidModule, block: HTMLElement, generation: number) {
  const canvas = block.querySelector<HTMLElement>("[data-mermaid-canvas]");
  const sourceNode = block.querySelector<HTMLElement>("[data-mermaid-source] code");
  const disclosure = block.querySelector<HTMLDetailsElement>("[data-mermaid-source]");
  const source = sourceNode?.textContent ?? "";
  if (!canvas || !source) return;
  const label = labelFor(block, canvas);

  const id = `rafelo-mermaid-${++renderCounter}`;
  try {
    const { svg } = await mermaid.render(id, source);
    if (generation !== renderGeneration) return;
    canvas.innerHTML = svg;
    const svgElement = canvas.querySelector("svg");
    if (svgElement) {
      svgElement.setAttribute("role", "img");
      svgElement.setAttribute("aria-label", label);
      svgElement.removeAttribute("aria-hidden");
      svgElement.removeAttribute("aria-roledescription");
    }
    if (disclosure) disclosure.open = false;
    block.classList.add("is-rendered");
    delete block.dataset.mermaidError;
  } catch {
    if (generation !== renderGeneration) return;
    document.getElementById(id)?.remove();
    document.getElementById(`d${id}`)?.remove();
    canvas.replaceChildren();
    if (disclosure) disclosure.open = true;
    block.classList.remove("is-rendered");
    block.dataset.mermaidError = "true";
  }
}

async function renderAll(generation: number) {
  const mermaid = await loadMermaid();
  if (generation !== renderGeneration) return;
  configure(mermaid);
  const blocks = [...document.querySelectorAll<HTMLElement>("[data-mermaid-block]")];
  for (const block of blocks) {
    if (generation !== renderGeneration) return;
    await renderBlock(mermaid, block, generation);
  }
}

export function initMermaidDiagrams() {
  const blocks = document.querySelectorAll<HTMLElement>("[data-mermaid-block]");
  if (blocks.length === 0) return;

  let lastTheme = document.documentElement.dataset.theme;
  const rerender = () => {
    const generation = ++renderGeneration;
    void renderAll(generation);
  };

  new MutationObserver(() => {
    const theme = document.documentElement.dataset.theme;
    if (theme === lastTheme) return;
    lastTheme = theme;
    rerender();
  }).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["data-theme"],
  });

  rerender();
}
