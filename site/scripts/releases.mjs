import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const scriptDir = dirname(fileURLToPath(import.meta.url));
const siteRoot = resolve(scriptDir, "..");
const referenceRoot = join(siteRoot, "src/content/docs/docs/reference");
const releasesRoot = join(referenceRoot, "releases");
const publicRoot = join(siteRoot, "public");
const publicReferenceRoot = join(publicRoot, "docs/reference");
const publicReleasesRoot = join(publicReferenceRoot, "releases");
const facts = JSON.parse(readFileSync(join(siteRoot, "src/generated/facts.json"), "utf8"));

const REPO = "yutna/rafelo";
const API_RELEASES = `https://api.github.com/repos/${REPO}/releases?per_page=100`;
const GITHUB_RELEASES = `https://github.com/${REPO}/releases`;
const LATEST_COUNT = 5;

function write(path, content) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
}

function frontmatter(fields) {
  const lines = ["---"];
  for (const [key, value] of Object.entries(fields)) {
    if (value !== undefined && value !== null) {
      const serialized =
        typeof value === "boolean" || typeof value === "number"
          ? String(value)
          : JSON.stringify(String(value));
      lines.push(`${key}: ${serialized}`);
    }
  }
  lines.push("---", "");
  return lines.join("\n");
}

function escapeHtml(value) {
  return String(value).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function escapeInline(value) {
  return escapeHtml(String(value).replace(/\s+/g, " ").trim()).replace(/\|/g, "&#124;");
}

function releaseName(release) {
  return (release.name ?? "").trim() || release.tag_name;
}

function formatDate(value) {
  return new Date(value).toISOString().slice(0, 10);
}

function validateRelease(release, seenTags) {
  if (!release || typeof release !== "object") {
    throw new Error("GitHub releases response contains an invalid release");
  }
  const { tag_name: tag, name, html_url: htmlUrl, published_at: publishedAt, body } = release;
  if (typeof tag !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(tag)) {
    throw new Error("GitHub releases response contains an invalid release tag");
  }
  if (seenTags.has(tag)) throw new Error(`GitHub releases response repeats tag ${tag}`);
  seenTags.add(tag);
  if (typeof htmlUrl !== "string" || !htmlUrl.startsWith(`https://github.com/${REPO}/releases/`)) {
    throw new Error(`GitHub release ${tag} has no GitHub release URL`);
  }
  if (typeof publishedAt !== "string" || Number.isNaN(Date.parse(publishedAt))) {
    throw new Error(`GitHub release ${tag} has no published date`);
  }
  if (typeof body !== "string") throw new Error(`GitHub release ${tag} has no body`);
  if (name !== null && name !== undefined && typeof name !== "string") {
    throw new Error(`GitHub release ${tag} has an invalid name`);
  }
}

async function fetchReleases() {
  const token = process.env.GITHUB_TOKEN;
  const headers = {
    Accept: "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "rafelo-site-build",
  };
  if (token) headers.Authorization = `Bearer ${token}`;

  const releases = [];
  const seenTags = new Set();
  let nextUrl = API_RELEASES;
  let pages = 0;
  while (nextUrl) {
    pages += 1;
    if (pages > 50) throw new Error("GitHub releases pagination did not end");
    const response = await fetch(nextUrl, { headers });
    if (!response.ok) {
      throw new Error(`GitHub releases request failed with HTTP ${response.status}`);
    }
    let items;
    try {
      items = await response.json();
    } catch {
      throw new Error("GitHub releases response was not JSON");
    }
    if (!Array.isArray(items)) throw new Error("GitHub releases response was not a list");
    for (const item of items) {
      validateRelease(item, seenTags);
      releases.push(item);
    }
    const link = response.headers.get("link") ?? "";
    const next = /<([^>]+)>;\s*rel="next"/.exec(link);
    if (next) {
      nextUrl = next[1];
    } else if (items.length === 100) {
      const url = new URL(nextUrl);
      const page = Number(url.searchParams.get("page") ?? "1");
      url.searchParams.set("page", String(page + 1));
      nextUrl = url.toString();
    } else {
      nextUrl = null;
    }
  }
  if (releases.length === 0) throw new Error("GitHub releases response was empty");
  return releases;
}

// Drop the leading generated-notes HTML comment, escape every tag, turn PR
// URLs and @mentions into links, and link the Full Changelog URL.
function cleanBody(rawBody) {
  let text = String(rawBody ?? "").replace(/\r\n?/g, "\n");
  text = text.replace(/^\s*<!--[\s\S]*?-->\s*/, "").trim();
  text = text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  text = text.replace(
    /https:\/\/github\.com\/yutna\/rafelo\/pull\/(\d+)/g,
    "[#$1](https://github.com/yutna/rafelo/pull/$1)",
  );
  text = text.replace(
    /^(\*\*Full Changelog\*\*:\s*)(https:\/\/github\.com\/yutna\/rafelo\/[^\s]+)\s*$/gm,
    "$1[$2]($2)",
  );
  text = text.replace(
    /(^|[^\w./-])@([A-Za-z0-9](?:[A-Za-z0-9-]{0,38})\b)/g,
    "$1[@$2](https://github.com/$2)",
  );
  return text;
}

function indexNotes(markdown) {
  const output = [];
  let inFence = false;
  for (const line of markdown.split("\n")) {
    if (/^\s*(```|~~~)/.test(line)) {
      inFence = !inFence;
      output.push(line);
      continue;
    }
    if (inFence) {
      output.push(line);
      continue;
    }
    const heading = line.match(/^#{1,6}\s+(.+)$/);
    if (heading) {
      if (output.length > 0 && output.at(-1) !== "") output.push("");
      output.push(`**${heading[1]}**`, "");
      if (markdown.endsWith(line)) output.pop();
      continue;
    }
    output.push(line);
  }
  return output.join("\n");
}

function releasePageBody(release, previous, next) {
  const tag = release.tag_name;
  const name = releaseName(release);
  const published = formatDate(release.published_at);
  const previousLink = previous
    ? `[← Previous release: ${previous.tag_name}](../${previous.tag_name}/)`
    : "";
  const nextLink = next ? `[Next release: ${next.tag_name} →](../${next.tag_name}/)` : "";
  const navigation = [previousLink, "[All releases](../../versions/)", nextLink]
    .filter(Boolean)
    .join(" · ");
  return [
    `**Tag:** \`${tag}\` · **Name:** ${escapeInline(name)} · **Published:** ${published}`,
    "",
    `[GitHub release](${release.html_url})`,
    "",
    cleanBody(release.body),
    "",
    "---",
    "",
    navigation,
    "",
  ].join("\n");
}

function releaseFrontmatter(release) {
  const tag = release.tag_name;
  const name = releaseName(release);
  const published = formatDate(release.published_at);
  return frontmatter({
    slug: `docs/reference/releases/${tag}`,
    title: name,
    description: `Release notes for ${tag}, published ${published}.`,
    tableOfContents: false,
  });
}

function updatingBody() {
  return [
    "## Updating an adopted app",
    "",
    "An adopted app records the release it came from in `KERNEL_VERSION` and merges each release with `bin/kernel_update` (`GEN-07`). The CI adoption job adopts N-1, updates to N, and runs the full gate.",
  ].join("\n");
}

function versionsIndexBody(releases) {
  const current = releases[0];
  const lines = [
    `This site is built from the repository at **VERSION ${facts.version}**. The current GitHub release is **${current.tag_name}** (published ${formatDate(current.published_at)}). [GitHub release](${current.html_url}).`,
    "",
    `GitHub Releases are the changelog: [rafelo releases](${GITHUB_RELEASES}). \`VERSION\` holds the release being prepared; the release pull request sets it and CI proves the release (\`script/ci/release --check\`, WF-05).`,
    "",
    `## Latest ${LATEST_COUNT} releases`,
  ];
  for (const release of releases.slice(0, LATEST_COUNT)) {
    const tag = release.tag_name;
    lines.push(
      "",
      `### [${tag}](../releases/${tag}/) — ${formatDate(release.published_at)}`,
      "",
      `**Name:** ${escapeInline(releaseName(release))} · [GitHub release](${release.html_url}) · [Release page](../releases/${tag}/)`,
      "",
      indexNotes(cleanBody(release.body)),
    );
  }
  lines.push(
    "",
    "## All releases",
    "",
    "| Tag | Name | Published | Page | GitHub |",
    "| --- | --- | --- | --- | --- |",
  );
  for (const release of releases) {
    const tag = release.tag_name;
    lines.push(
      `| ${tag} | ${escapeInline(releaseName(release))} | ${formatDate(release.published_at)} | [Notes](../releases/${tag}/) | [GitHub](${release.html_url}) |`,
    );
  }
  lines.push("", updatingBody());
  return lines.join("\n");
}

function unavailableIndexBody() {
  const currentTag = facts.latestTag ?? `v${facts.version}`;
  return [
    `This site is built from the repository at **VERSION ${facts.version}**. The latest release tag in the repository is **${currentTag}**.`,
    "",
    `**Release notes unavailable in this build.** The GitHub releases API could not be read while this site was built, so the per-release pages are not generated here. See [rafelo releases on GitHub](${GITHUB_RELEASES}).`,
    "",
    updatingBody(),
  ].join("\n");
}

function appendIndexToLlmsFull(body) {
  const path = join(publicRoot, "llms-full.txt");
  if (!existsSync(path)) return;
  const current = readFileSync(path, "utf8").trimEnd();
  writeFileSync(path, `${current}\n\n---\n\n# Versions and changelog\n\n${body}\n`);
}

async function main() {
  const token = process.env.GITHUB_TOKEN;
  let releases = null;
  let unavailable = null;
  try {
    releases = await fetchReleases();
  } catch (error) {
    if (token) throw new Error(`releases: failed to fetch GitHub releases: ${error.message}`);
    unavailable = error;
    console.warn(
      `releases: warning: GitHub releases unavailable without GITHUB_TOKEN (${error.message}); writing the index without release notes`,
    );
  }

  rmSync(releasesRoot, { recursive: true, force: true });
  rmSync(publicReleasesRoot, { recursive: true, force: true });
  mkdirSync(releasesRoot, { recursive: true });
  mkdirSync(publicReleasesRoot, { recursive: true });

  const indexFrontmatter = frontmatter({
    title: "Versions and changelog",
    description: "The current release, the latest release notes and every release.",
    tableOfContents: false,
  });

  if (unavailable) {
    const body = unavailableIndexBody();
    write(join(referenceRoot, "versions.md"), `${indexFrontmatter}${body}\n`);
    write(join(publicReferenceRoot, "versions.md"), `# Versions and changelog\n\n${body}\n`);
    appendIndexToLlmsFull(body);
    console.log("releases: wrote the versions index without release notes");
    return;
  }

  const ordered = [...releases].sort(
    (a, b) => Date.parse(b.published_at) - Date.parse(a.published_at),
  );
  const chronological = [...ordered].reverse();
  for (const release of ordered) {
    const index = chronological.findIndex((candidate) => candidate.tag_name === release.tag_name);
    const previous = index > 0 ? chronological[index - 1] : null;
    const next = index < chronological.length - 1 ? chronological[index + 1] : null;
    const body = releasePageBody(release, previous, next);
    write(join(releasesRoot, `${release.tag_name}.md`), `${releaseFrontmatter(release)}${body}\n`);
    write(join(publicReleasesRoot, `${release.tag_name}.md`), `# ${release.tag_name}\n\n${body}\n`);
  }

  const body = versionsIndexBody(ordered);
  write(join(referenceRoot, "versions.md"), `${indexFrontmatter}${body}\n`);
  write(join(publicReferenceRoot, "versions.md"), `# Versions and changelog\n\n${body}\n`);
  appendIndexToLlmsFull(body);
  console.log(`releases: ${ordered.length} release pages, versions index updated`);
}

await main();
