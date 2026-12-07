export function report(href: string): void {
  void new URL(href, "blob:https://evil.example/id");
}
