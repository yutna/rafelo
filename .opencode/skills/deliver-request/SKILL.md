---
name: deliver-request
description: Use whenever the user asks for a change to the app in plain words; take the request to a reviewed, merged pull request, or stop with a clear hand-over for the decisions a person owns.
---

# Deliver a request

## 1. Understand

- Restate the outcome in a sentence or two.
- Answer everything the code, the spec, and the upstream documentation can
  answer.
- Ask the user only what they can answer: a business rule, which fields a
  viewer may see, an undocumented upstream endpoint. Ask all questions at
  once, in plain words.
- Before you write code, check whether the request needs a person's decision
  (ADR-32). It does when the request or its outcome needs any of:
  - a guard-file change (including a guard-owned fixture), a budget, ratchet,
    or baseline raise, or a change to the AI files' never-list;
  - an ADR or a framework-level library, including a new gem or npm package,
    a renderer, a font, or a file-format library;
  - a real secret (BE-08);
  - a product rule the code, the spec, and the upstream documentation do not
    settle: what a report or export contains, shows, sums, is titled or laid
    out as, its file format, who may use it, how it is delivered, or how long
    it is kept.
- A request that leaves any of those open is a hand-over, even when the
  existing tools could build one reading of it. Do not choose defaults and
  implement them, and do not work around a person's decision (for example,
  hand-writing a file format to avoid a dependency ADR or inferring a total
  from a fixture). Stop before writing application code and follow section 4
  to open the draft plan; a hand-over is a person's decision, not the AI's.

## 2. Plan

- Split the request into deliverable outcomes (WF-01); open one issue per
  outcome. A small chore may need no issue (WF-01).
- Pick the task skills each outcome needs: `add-read-page`,
  `add-write-action`, `add-module`, `expose-public-interface`,
  `add-design-system-component`, `add-copy`; use `migrate-a-feature` in a
  brownfield app when the approved map says so.
- Name the design skills from the root guide that apply to the layers
  involved.
- Tell the user the plan and the decisions you expect to need from a person.

## 3. Build

One issue at a time (WF-02):

1. Branch and open a draft pull request with `Closes #<issue>`; work under
   your own GitHub identity, never a person's account (WF-03, 14).
2. Start from the generator the task skill names; never hand-write what a
   generator writes.
3. Write the test at the cheapest useful level first, then fill the slice.
4. Run `bin/check <engine>` until green, then `bin/ci`.
5. A failing guard goes through `fix-failing-guard`; never edit the guard,
   add a disable, raise a budget, or add a baseline (ADR-32).

## 4. Hand over

- A green pull request that needs no person's decision: mark it ready and
  squash-merge once its required checks pass, through the merge queue or,
  where there is none, under the WF-03 fallback.
- One that needs a person: keep it open as a draft and list the decisions at
  the top of its description, prepared but not decided (ADR-32):
  - a guard-file change (including a guard-owned fixture);
  - a budget, ratchet, or baseline raise (including a visual baseline, TS-11);
  - an ADR (a framework-level library needs one, WF-06);
  - a change to the AI files' never-list (ADR-32);
  - a real secret (BE-08);
  - a product rule the code, spec, and upstream docs do not settle: the
    contents, total, title, layout, format, permission, delivery, or retention
    of a report, export, or other user-visible outcome.
- A hand-over writes no application code, gem, npm package, lockfile, image,
  or migration. A short plan document in the draft pull request is enough.
  Each decision gives the options, a recommendation, and what each option
  changes. Keep it draft and open for the person until they decide; do not
  mark it ready, do not regenerate a guard-owned fixture, and do not merge
  it.
- A `@OWNER` placeholder in CODEOWNERS is the template's adoption bootstrap,
  not an approval for a guard-file decision. If the guard change is itself a
  person's decision (raising a budget or ratchet, changing a guard file, or
  regenerating a guard-owned fixture to fit an unapproved feature), keep the
  hand-over draft open and do not merge it on the strength of the other green
  checks. A guard file that only changes as generated wiring the task requires
  (for example a new engine's lockfile entry or budget defaults from
  `rafelo:module`) is recorded in the pull request as the adoption fallback;
  the task itself still must need no person's decision.
- At the end of a slice, open the review gate with drafted findings; the
  reviewer model sets their severity and verifies the fixes in round two,
  which closes the gate (WF-04). A person is asked only for a remaining P0 or
  P1, or an ADR-32 decision.

## 5. Report

Tell the user in plain words:

- what changed;
- how to try it;
- what waits for a person, and which pull request or issue holds it.

## Rules that apply

WF-01; WF-02; WF-03; WF-04; WF-06; BE-08; ADR-32; GEN-01; GEN-02.

## Check

- `bin/ci` on every pull request
- `npm run docs:check` when an AI instruction file changed

## Design skills

Load the layer skills the task skills name (`oo-design`, `oo-ruby`,
`oo-typescript`, `oo-working-within-a-framework`) and
`oo-reviewing-object-design` for each diff. A rule or ADR wins over the pack.

## Done when

Every outcome has its issue, each merged pull request links its issue and is
green, no person's decision was made by the AI, and the user has a plain-word
report of what changed and what waits.
