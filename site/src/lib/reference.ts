import facts from "../generated/facts.json";

export type RuleFact = (typeof facts.rules.items)[number];

export function findRule(id: string): RuleFact {
  const rule = facts.rules.items.find((candidate) => candidate.id === id);
  if (!rule) throw new Error(`Unknown rule id: ${id}`);
  return rule;
}

export function ruleHref(id: string): string {
  const rule = findRule(id);
  return `https://github.com/yutna/rafelo/blob/main/docs/architecture/${rule.file}`;
}

export function quickstartHref(): string {
  return `${import.meta.env.BASE_URL}docs/`;
}
