# Rafelo website

The Astro + Starlight site for Rafelo: a custom landing page at `/rafelo/` and guide-first documentation with a generated Reference at `/rafelo/docs/`. GitHub Pages publishes it through `.github/workflows/pages.yml`.

## Develop and build

Use the Node and npm versions from the repository's `mise.toml` (Node 26.13.0, npm 12.2.2).

```sh
cd site
npm ci
npm run dev       # local development server
npm run build     # static output in site/dist/
npm run preview   # serve site/dist/
```

`npm run dev` and `npm run build` run `prebuild`/`predev`: `npm run facts` and `npm run reference`.

## Build-time content

The site never types a repository fact or keeps a copy of the reference by hand.

- `scripts/facts.mjs` reads the repository at build time and writes `src/generated/facts.json` (ignored): rule counts and families, rule anchors, ADRs, task skills, canary suite counts, stack versions, generators, and the Quickstart commands from `README.md` and `template/adopter/README.md` at the latest release tag.
- `scripts/reference.mjs` copies `docs/architecture/*.md` into the Starlight content collection under `src/content/docs/docs/reference/` (ignored), adds "Used in" links from each rule to the guides that cite it, and generates the rules and glossary pages. It also writes Markdown versions of every page under `public/docs/` plus `public/llms.txt` and `public/llms-full.txt` (ignored).
- `scripts/releases.mjs` reads every GitHub release from the API (with `GITHUB_TOKEN` in CI; without one locally it falls back to a warning and an unavailable note) and generates the Versions and changelog index plus one page per release under `src/content/docs/docs/reference/`, with their Markdown versions under `public/docs/reference/` (both ignored).
- Never edit generated files. Edit the page sources under `src/content/docs/docs/`, the components under `src/components/`, or the repository docs it renders.

## Layout

- `src/pages/index.astro` and `src/styles/landing.css`: Night Shift landing page with its motion controls.
- `src/content/docs/docs/`: guide pages (Start here, Quickstart, Tutorial, How-to, Working with AI, Operate, Adopt) as MDX.
- `src/components/docs/`: Starlight overrides for the Blueprint layout C (header, left rail and step column, guide title, footer, journey map, figures).
- `src/data/docs-structure.mjs`: guide groups and steps used by the rail, journey map, pagination and generated pages.
- `src/scripts/landing.ts` and `src/scripts/docs.ts`: motion, copy, and copy-page-as-Markdown behaviour.

## Checks

From the repository root:

```sh
npx prettier --check .
npm run lint
```

In `site/`:

```sh
npm ci && npm run build
```

Then serve `site/dist/` and check the pages with Playwright (links, theme toggle, copy buttons, motion controls, reduced motion, 360 px overflow) and Lighthouse accessibility (>= 95 on landing and a docs page).

The site depends on no runtime third-party requests: fonts are self-hosted through `@fontsource` and search uses Starlight's built-in Pagefind index.
