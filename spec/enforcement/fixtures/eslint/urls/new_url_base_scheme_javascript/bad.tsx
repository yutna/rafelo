export function report(href: string): void {
  void new URL(href, "javascript:alert(1)");
}
