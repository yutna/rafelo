export function report(href: string): void {
  void new URL(href, "//evil.example");
}
