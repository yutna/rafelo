function escapeHtml(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

// Sätteri mdast plugin: turn ```mermaid fences into a diagram canvas plus a
// source disclosure. The source is emitted as escaped text so it stays
// readable and copyable without JavaScript, and Expressive Code never treats
// the fence as a highlighted code block.
export function mermaidMarkdownPlugin() {
  let lastHeading = "";

  return {
    name: "rafelo-mermaid",
    before() {
      lastHeading = "";
    },
    heading(node, context) {
      lastHeading = context.textContent(node).trim();
    },
    code(node, context) {
      if (node.lang !== "mermaid") return;
      const label = lastHeading ? `${lastHeading} — Mermaid diagram` : "Mermaid diagram";
      const attributes = escapeHtml(label);
      const source = escapeHtml(node.value);
      const html = [
        '<figure class="mermaid-block" data-mermaid-block>',
        `<div class="mermaid-canvas" data-mermaid-canvas data-mermaid-label="${attributes}" tabindex="0"></div>`,
        `<details class="mermaid-source" data-mermaid-source open>`,
        "<summary>Show diagram source</summary>",
        `<pre><code class="language-mermaid">${source}</code></pre>`,
        "</details>",
        "</figure>",
      ].join("");
      context.replaceNode(node, { raw: html, mdxExpressions: false });
    },
  };
}
