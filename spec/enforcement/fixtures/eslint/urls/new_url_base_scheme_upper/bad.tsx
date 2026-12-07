export function report(href: string): void {
  void new URL(href, "HTTPS://evil.example");
}
