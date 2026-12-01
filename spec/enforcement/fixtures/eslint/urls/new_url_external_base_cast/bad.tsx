export function report(href: string): void {
  void new URL(href, "https://evil.example" as const);
}
