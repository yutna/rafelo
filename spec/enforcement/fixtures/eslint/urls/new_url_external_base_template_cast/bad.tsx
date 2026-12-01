const host = "evil.example";

export function report(href: string): void {
  void new URL(href, `https://${host}` as const);
}
