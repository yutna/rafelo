import facts from "../generated/facts.json";

export type RuleFact = (typeof facts.rules.items)[number];

const base = import.meta.env.BASE_URL;

export function findRule(id: string): RuleFact {
  const rule = facts.rules.items.find((candidate) => candidate.id === id);
  if (!rule) throw new Error(`Unknown rule id: ${id}`);
  return rule;
}

export function ruleHref(id: string): string {
  if (/^ADR-\d+$/.test(id)) {
    const decision = facts.decisions.items.find((candidate) => candidate.id === id);
    if (!decision) throw new Error(`Unknown decision id: ${id}`);
    return `${base}docs/reference/${decision.referenceSlug}/#${decision.anchor}`;
  }
  const rule = findRule(id);
  return `${base}docs/reference/${rule.referenceSlug}/#${rule.anchor}`;
}

export function ruleTitle(id: string): string {
  if (/^ADR-\d+$/.test(id)) {
    const decision = facts.decisions.items.find((candidate) => candidate.id === id);
    if (!decision) throw new Error(`Unknown decision id: ${id}`);
    return decision.title;
  }
  return findRule(id).title;
}

export function quickstartHref(): string {
  return `${base}docs/quickstart/install-prerequisites/`;
}
