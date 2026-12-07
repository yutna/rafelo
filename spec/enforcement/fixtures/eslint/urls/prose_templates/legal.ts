export function catalogKey(name: string): string {
  return `app:${name}`;
}

export function canaryMessage(name: string): string {
  return `docs:canary: ${name}`;
}
