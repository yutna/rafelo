const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

function setupMotion(section: HTMLElement) {
  const pauseButton = section.querySelector<HTMLButtonElement>("[data-motion-pause]");
  const replayButton = section.querySelector<HTMLButtonElement>("[data-motion-replay]");
  let state: "idle" | "running" | "paused" | "final" = "idle";

  const setState = (next: typeof state) => {
    state = next;
    section.dataset.motionState = next;
    if (pauseButton) {
      pauseButton.textContent = next === "paused" ? "Resume" : "Pause";
      pauseButton.setAttribute("aria-pressed", next === "paused" ? "true" : "false");
      pauseButton.disabled = next === "final";
    }
    if (replayButton) replayButton.disabled = next === "final";
  };

  const start = () => {
    if (reducedMotion.matches) {
      setState("final");
      return;
    }
    setState("running");
  };

  if (reducedMotion.matches) {
    setState("final");
  } else {
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting) && state === "idle") {
          start();
          observer.disconnect();
        }
      },
      { threshold: 0.18 },
    );
    observer.observe(section);
  }

  pauseButton?.addEventListener("click", () => {
    if (state === "running") setState("paused");
    else if (state === "paused") setState("running");
  });

  replayButton?.addEventListener("click", () => {
    if (reducedMotion.matches) return;
    setState("idle");
    void section.offsetWidth;
    setState("running");
  });

  reducedMotion.addEventListener("change", (event) => {
    if (event.matches) setState("final");
  });
}

for (const section of document.querySelectorAll<HTMLElement>("[data-motion]")) {
  setupMotion(section);
}

function labelCodeRegions() {
  const all = document.querySelectorAll<HTMLElement>(".expressive-code pre");
  let next = 0;
  for (const pre of all) {
    if (pre.getAttribute("role") !== "region") pre.setAttribute("role", "region");
    if (!pre.hasAttribute("tabindex")) pre.setAttribute("tabindex", "0");
    if (!pre.getAttribute("aria-label")) {
      next += 1;
      const title = pre.closest("figure")?.querySelector(".title")?.textContent?.trim();
      pre.setAttribute("aria-label", `${title ? `${title} — ` : ""}code block ${next}`);
    }
  }
  for (const pre of document.querySelectorAll<HTMLElement>(".mermaid-source pre")) {
    if (!pre.hasAttribute("tabindex")) pre.setAttribute("tabindex", "0");
  }
}

labelCodeRegions();

if (document.querySelector("[data-mermaid-block]")) {
  void import("./mermaid").then(({ initMermaidDiagrams }) => initMermaidDiagrams());
}

window.addEventListener("load", labelCodeRegions);
new MutationObserver(labelCodeRegions).observe(document.documentElement, {
  subtree: true,
  childList: true,
  attributes: true,
  attributeFilter: ["role"],
});

for (const table of document.querySelectorAll<HTMLTableElement>(".sl-markdown-content table")) {
  table.setAttribute("tabindex", "0");
}

for (const cell of document.querySelectorAll<HTMLTableCellElement>(
  ".sl-markdown-content thead th",
)) {
  if (cell.textContent?.trim()) continue;
  const label = document.createElement("span");
  label.className = "sr-only";
  label.textContent = "Aspect";
  cell.append(label);
}

let copyReset: number | undefined;
document.addEventListener("click", (event) => {
  const target = event.target as Element | null;
  const pageButton = target?.closest<HTMLButtonElement>("[data-copy-page]");
  if (pageButton) {
    const label = pageButton.querySelector<HTMLElement>("[data-copy-page-label]");
    const path = `${window.location.pathname.replace(/\/$/, "")}.md`;
    void (async () => {
      let copied = false;
      try {
        const response = await fetch(path);
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        const text = await response.text();
        if (navigator.clipboard) {
          await navigator.clipboard.writeText(text);
          copied = true;
        }
      } catch {
        copied = false;
      }
      if (label) label.textContent = copied ? "✓ Copied page" : "Copy failed";
      pageButton.dataset.copied = copied ? "true" : "false";
      window.setTimeout(() => {
        if (label) label.textContent = "⧉ Copy page for AI";
        delete pageButton.dataset.copied;
      }, 1600);
    })();
    return;
  }

  const button = target?.closest<HTMLButtonElement>("[data-copy]");
  if (!button) return;
  const value = button.getAttribute("data-copy") ?? "";
  const label = button.querySelector<HTMLElement>("[data-copy-label]");
  void (async () => {
    let copied = false;
    try {
      if (navigator.clipboard) {
        await navigator.clipboard.writeText(value);
        copied = true;
      }
    } catch {
      copied = false;
    }
    if (!copied) {
      const input = document.createElement("textarea");
      input.value = value;
      input.setAttribute("readonly", "");
      input.style.position = "fixed";
      input.style.opacity = "0";
      document.body.append(input);
      input.select();
      try {
        copied = document.execCommand("copy");
      } catch {
        copied = false;
      }
      input.remove();
    }
    if (!label) return;
    label.textContent = copied ? "Copied" : "Press Ctrl+C";
    button.dataset.copied = copied ? "true" : "false";
    window.clearTimeout(copyReset);
    copyReset = window.setTimeout(() => {
      label.textContent = "⧉ copy";
      delete button.dataset.copied;
    }, 1600);
  })();
});
