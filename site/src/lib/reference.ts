import facts from "../generated/facts.json";

export type RuleFact = (typeof facts.rules.items)[number];

export function findRule(id: string): RuleFact {
  const rule = facts.rules.items.find((candidate) => candidate.id === id);
  if (!rule) throw new Error(`Unknown rule id: ${id}`);
  return rule;
}

export function ruleHref(id: string): string {
  if (/^ADR-\d+$/.test(id)) {
    return "https://github.com/yutna/rafelo/blob/main/docs/architecture/10_decisions.md";
  }
  const rule = findRule(id);
  return `https://github.com/yutna/rafelo/blob/main/docs/architecture/${rule.file}`;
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
  return `${import.meta.env.BASE_URL}docs/`;
}
