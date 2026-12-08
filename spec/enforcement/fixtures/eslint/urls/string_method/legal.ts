export function withoutTerm(value: string, term: string): string {
  return value.replace("/" + term, "");
}
