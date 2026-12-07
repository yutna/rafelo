export function report(href: string): void {
  void new URL(href, "mailto:help@example.com");
}
