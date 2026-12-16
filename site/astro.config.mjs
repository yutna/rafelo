import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";

export default defineConfig({
  site: "https://yutna.github.io",
  base: "/rafelo/",
  trailingSlash: "always",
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
