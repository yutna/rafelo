const base = "https://evil.example";

export function report(href: string): void {
  void new URL(href, base);
}
