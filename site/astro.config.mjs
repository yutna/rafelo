import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";
import { satteri } from "@astrojs/markdown-satteri";
import { mermaidMarkdownPlugin } from "./src/lib/mermaid-markdown.mjs";

export default defineConfig({
  site: "https://yutna.xyz",
  base: "/rafelo/",
  trailingSlash: "always",
  markdown: {
    processor: satteri({
      mdastPlugins: [mermaidMarkdownPlugin],
    }),
  },
  integrations: [
    starlight({
      title: "Rafelo Docs",
      description: "Guides for building a Rails BFF with Rafelo.",
      logo: {
        src: "./src/assets/layers.svg",
        alt: "Rafelo",
      },
      customCss: ["./src/styles/base.css", "./src/styles/docs.css"],
      components: {
        ThemeProvider: "./src/components/ThemeProvider.astro",
        ThemeSelect: "./src/components/ThemeSelect.astro",
        Header: "./src/components/docs/DocsHeader.astro",
        Sidebar: "./src/components/docs/DocsSidebar.astro",
        PageTitle: "./src/components/docs/GuideTitle.astro",
        Footer: "./src/components/docs/GuideFooter.astro",
      },
      sidebar: [],
    }),
  ],
});
