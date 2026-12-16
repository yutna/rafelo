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
    if (replayButton) {
      replayButton.disabled = next === "final";
    }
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
    // Force a style flush so the animations restart from their first frame.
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

let copyReset: number | undefined;
document.addEventListener("click", (event) => {
  const target = event.target as Element | null;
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
      label.textContent = "Copy";
      delete button.dataset.copied;
    }, 1600);
  })();
});
